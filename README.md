# wang-redis

English | [简体中文](README-CN.md)

A synchronous RESP2 Redis client written in Wang, using native TCP byte buffers
and a shared bounded streaming/offline parser. One caller per connection.

## Supported

- Connect / ConnectUrl; bounded `ConnectLocalAuthenticated`; PING, SELECT, GET/SET/SET EX/DEL/EXISTS/INCR
- HASH, LIST and PUBLISH command helpers; `Command` for ordinary string arguments
- `TryCommand` returns structured success, top-level Redis errors and explicit
  protocol errors; valid server errors do not discard a synchronized connection
- `RespDecodeChecked` parses exactly one complete offline reply, preserving
  null versus empty values; validates CRLF, signed integers, UTF-8 and bounds
- `AdoptSocket` transfers an open TCP connection to the client with custom
  receive cap and socket timeout. Default cap 16 MiB; line limit 8 KiB,
  nesting depth 32, 4096 total reply nodes.
- Bounded synchronous `TryPipeline` and `TryTransaction` (MULTI/EXEC); see respective contracts.
- Bounded length before allocation and full reads/writes. Protocol failures
  close the connection; repeated `Close` is harmless.

```wang
import Redis;
fn main() {
    var client = Redis.Connect("127.0.0.1", 6379);
    Io.Println(client.Ping());
    client.Set("player:1", "Neko");
    Io.Println(client.Get("player:1"));
    client.Close();
}
```

## Limits

Plain TCP only; use a trusted local development server. Legacy AUTH is plaintext; do not send credentials over untrusted networks. The bounded authenticated connection API enforces literal 127.0.0.1:port and never echoes credentials. Invalid UTF-8 binary replies explicitly fail rather than
being silently replaced; general binary command values, RESP3, Cluster, Sentinel, pattern Pub/Sub and general Lua programming and pooling remain outside this implementation. Dedicated bounded binary single- and multi-channel subscribers are described below. Nested errors in ordinary arrays fail rather than becoming ambiguous strings; top-level EXEC command errors are typed separately. `Command` retains trap-style error semantics; Net
transport errors may also trap, not all failures are recoverable.
The socket timeout is not a total operation or connect deadline.

## Test (2026-12-28)

Wang 1.0.9 release compiler, Apple Silicon:
`wang test tests --strict -j 1` and
`wang test tests --strict --native -j 1` each 9/9 passed, zero unsupported.
Real local TCP mock validates split UTF-8 bytes, binary rejection,
successive commands, recoverable top-level server error, oversize rejection,
idempotent close and exact wire request; offline tests cover signed integer
limits, null arrays, trailing bytes, bad CRLF and depth bounds.
No real Redis broker, WBC, Linux, Windows or TLS test this round.

## Game backend coordination (2026-12-28)

`AcquireLease(client, leaseKey, fenceKey, ownerToken, ttlMs)` atomically checks
availability, increments a separate persistent Redis counter, sets the
owner token with expiry and returns the exact signed 64-bit fence. Busy
is an ordinary successful result with `Acquired=false`; no fence is consumed.
`RenewLease` and `ReleaseLease` compare the owner token atomically with Lua
before mutating; a stale owner cannot delete or renew another owner's lease.

```wang
var owner = "caller-provided-unique-token";
var lease = Redis.AcquireLease(client, "game:player:lease", "game:player:fence", owner, 30000);
if (lease.Ok && lease.Acquired) {
    // Downstream write must reject fencing values lower than its last accepted value.
    // ...
    var released = Redis.ReleaseLease(client, "game:player:lease", owner);
}
```

Generate a new unpredictable unique token at the application boundary for each
acquisition. Lease and fence keys must be reserved, and the counter must have
no TTL or eviction policy; cluster deployments require matching key hash tags.
Fencing only protects downstream resources that actually enforce monotonic
tokens. Redis failover, restart or data loss can roll back a single-primary
counter or lease; this is not a quorum lock or consensus algorithm. Treat I/O
failure after dispatch as an unknown outcome and do not replay automatically.

`ClaimOnce(client, messageKey, ttlMs)` uses SET NX PX; suitable for an expiring
dedup marker, **not** an exactly-once delivery guarantee. It cannot atomically
commit arbitrary downstream work. A crashed actor may have claimed a marker
without doing the work; use an outbox/transactional design for durable delivery.

**New receipt:** VM/native unit tests 10/10 each. Three integration tests
passed in both VM and native against isolated localhost Redis **8.0.2** (two
independent clients): mutual ownership, stale renew/release rejection,
TTL extension, monotonic fencing above 2^53 (avoids Lua double rounding),
and atomic expiry-based duplicate markers. No external service or credentials.
Test server was an ephemeral non-persistent process whose PID was checked
before running and cleaned after the test. The test host does not propagate
shell environment into VM tests; this run copied `integration/Lease.test.wang`
into an owned temporary fixture with only `Port()` and `Prefix()` replaced
by the verified local server port and per-run test prefix, then ran
`wang test <fixture> --strict -j 1` and
`wang test <fixture> --strict --native -j 1`. Fixture and test server data removed.


2026-12-29: canonical Wang `const` declaration migration. Current Mac arm64
compiler passed strict VM/native targeted suites 10/10 each. Earlier live
service receipts are unchanged; this is not a new live-service or TLS claim.

## Bounded synchronous pipeline (2026-12-29)

`client.TryPipeline(commands: List<[string]>, timeoutMs: int32)` validates
all commands locally, sends one concatenated RESP2 batch, and reads ordered
replies. It accepts 1–64 commands, up to 4,096 arguments each, a conservative
1 MiB total encoded-request limit and a caller-selected 1–60000 ms monotonic
transport deadline (starts after validation). The reply-byte limit adopted
by the client and a 4,096-node structural limit apply to the **whole batch**.
The successful pipeline restores ordinary blocking socket mode.

Only one-response, non-streaming operations are accepted: PING, GET, MGET,
SET, MSET, DEL, EXISTS, INCR/INCRBY, DECR/DECRBY, HGET/HSET/HDEL/HEXISTS,
LPUSH/RPUSH/LPOP/RPOP/LRANGE/LLEN, EXPIRE/PEXPIRE/TTL/PTTL and PUBLISH.
Commands that alter connection protocol, subscription mode, authentication or
reply mode are not allowed in a pipeline. Argument shape is still checked by
the server, so top-level Redis errors are normal ordered reply objects.

```wang
var commands: List<[string]> = List.New();
commands.Push(["SET", "player:42:state", "online"]);
commands.Push(["INCR", "game:joins"]);
var batch = client.TryPipeline(commands, 1000);
if (batch.Ok) {
    // Check every Reply.Ok, since batch.Ok means all frames were read.
    Assert(batch.Replies.Get(0).Ok);
}
```

- `Ok=true` means all replies parsed, **not** that every operation succeeded.
- A local prevalidation failure sends nothing and has `UnknownOutcome=false`.
- A send/receive/framing/deadline failure after dispatch closes the socket,
  returns the confirmed reply prefix and `UnknownOutcome=true` for unresolved
  operations. Never replay a write automatically. Even confirmed server errors
  do not roll back other commands. No transaction, durability, exactly-once,
  duplex streaming, TLS or throughput guarantee. Relative to older APIs, raw
  socket ownership/setup/connect can still trap; this is not universal recovery.

Current Mac arm64 compiler: strict VM/native 14/14 each. Local TCP mock tests
check ordered UTF-8/null/error frames, validation with zero writes, cumulative
reply cap, 100 ms stalled partial reply with a confirmed prefix and exact one
request sequence, fail-close. Separately, the standalone
`integration/Pipeline.wang` passed VM and native AOT against a PID-verified
disposable loopback-only Redis 8.0.2 process (16 MiB maxmemory, no persistence);
process and owned build scratch removed. It verifies six actual responses
including a server error, MGET null, INCR/INCRBY, and confirms a rejected batch
performed no writes. No external/production Redis, Linux or TLS test.

Ownership compatibility follow-up: RESP reader and readiness polling mutate their own receiver-owned storage; reply and pipeline result construction transfers local values rather than returning borrowed inputs. Current canonical `wang check .` reports single-owner OK, strict VM/native 14/14 each. No new transport or production claims.

## Bounded local AUTH and transactions

`ConnectLocalAuthenticated("127.0.0.1:6379", username, password, timeoutMs, replyLimit)` is a recoverable explicit localhost-only connection and AUTH admission. Username empty requests RESP2 legacy password AUTH; a nonempty username uses ACL AUTH. Timeout 1–60000 ms spans dial and authentication; reply limit 1 byte–16 MiB, username ≤256 bytes and nonempty password ≤4096 bytes. Only canonical numeric 127.0.0.1:port is accepted, never arbitrary DNS/remote credentials. Failure returns a closed client and fixed diagnostic; no credentials are echoed or stored in the client. TLS/remote AUTH are not supported by this API. After success, legacy commands retain ordinary socket timeout semantics.

`client.TryTransaction(commands, timeoutMs)` is the bounded one-owner MULTI/EXEC lane. Locally validates 1–64 ordinary pipeline-allowlisted commands, up to 4096 args per command and 1 MiB wire budget including controls, then sends MULTI and requires exact `+OK`, batches queued commands and requires exact `+QUEUED` for each, then attempts EXEC. One monotonic transport deadline after local validation, whole reply-byte and 4096-node budgets. Use only an idle ordinary synchronized connection; do not mix arbitrary subscription/reply-mode changes or a preexisting MULTI. A separate caller-owned WATCH may precede it; RESP2 null EXEC array is a known optimistic abort (no commit), and the connection remains synchronized. WATCH/read setup is not included in the transaction deadline.

- `Ok=true, Committed=true` means an exact EXEC array arrived, not that every command succeeded. Inspect each ordered `Reply.Ok`/`ServerError`. Redis **does not roll back** other commands for an execution-time error. Runtime WRONGTYPE is one ordered error item; following commands may succeed. Nested errors inside a command's own array remain unsupported.
- Prevalidation sends nothing; failure while MULTI/queueing closes before EXEC, so no transactional write was dispatched and `UnknownOutcome=false`. Failure after attempted EXEC returns no partial replies, closes and sets `UnknownOutcome=true`; reconcile rather than automatically retrying. A known WATCH abort is `Ok=false, Committed=false, UnknownOutcome=false`. No durability, failover, cluster, consensus or exactly-once guarantee.

`integration/RunAuthTransaction.sh` starts only its own synthetic ACL Redis on a random loopback port, verifies child PID through authenticated INFO, disables persistence, uses an owned temporary directory and removes just its own process/build/credentials. Local Redis 8.0.2 actual VM/native both passed wrong auth/closed client, explicit reconnect, committed ordered results, execution WRONGTYPE with later successful command, zero-write local validation, queue rejection before EXEC, and WATCH conflict. Existing local Redis service was untouched. One new local TCP mock test (four cases: pre-EXEC EOF, post-EXEC EOF, malformed reply count, post-EXEC timeout) plus 14 affected existing tests passed independently in VM/native (15 each). Strict package and both consumer checks passed. Compiler SHA-256 `7b7948e17b5af4ac9f3f05f23da18bb39e177109dc383368745f605794756e7a`. No remote service, actual user credentials, TLS, WBC, Linux or Windows acceptance.

## Dedicated bounded single-channel subscriber

`ConnectLocalSubscribed(address, username, password, channel, timeoutMs, frameLimit)`
opens a separate single-owner RESP2 connection on canonical literal
127.0.0.1 only. The same deadline spans connect, synthetic/trusted ACL AUTH,
SUBSCRIBE and exact single-channel ACK, with no alternate auth or remote
plaintext credentials. Channel UTF-8 bytes 1–1024, timeout 1–60000 ms and frame
cap 64 B–16 MiB; failed admission returns state `closed` and fixed diagnostic.

`Receive(timeoutMs)` returns exactly one complete `SubscriptionEvent`:
`message` with exact binary `Payload:bytes` (including NUL, empty and malformed
UTF-8; `Utf8` explicitly indicates safe text), or `idle` only when no frame
prefix was consumed before the deadline. Partial frame timeout, malformed
RESP, cap, wrong channel, unexpected ACK or EOF fail closed; no partial payload.
`ReceiveWithCancellation(timeoutMs, token)` checks the cancellation token in
bounded readiness slices (20 ms maximum), closes and returns `cancelled` even
if a frame was partially received. These are cooperative deadlines, not an
OS scheduling guarantee. Close is idempotent.

`BeginUnsubscribe(timeoutMs)` sends the single channel unsubscribe and enters
`unsubscribing`; continue Receive until the exact `unsubscribed` ACK (count 0),
after which the socket closes. Messages queued before this ACK remain ordered
and must be delivered, not discarded. The control deadline includes send and
all reads through ACK, and shorter Receive deadlines may return idle without
extending it. Repeated unsubscribe is rejected. No arbitrary command, pattern, background reader or unbounded application queue is exposed. The original single-channel API remains supported; see bounded multi-channel below.
The server/OS may disconnect a slow reader; Redis Pub/Sub is non-durable:
no replay, resume, delivery confirmation, at-least-once or exactly-once.
Reconnect explicitly and resynchronize authoritative game state yourself.

```wang
const sub = Redis.ConnectLocalSubscribed("127.0.0.1:6379", user, password, "game:events", 1000, 65536);
if (sub.State == "subscribed") {
    const event = sub.ReceiveWithCancellation(500, token);
    if (event.Ok && event.Kind == "message" && event.Utf8) {
        Io.Println(event.Payload.AsString());
    }
    sub.Close();
}
```

Actual PID-verified disposable local Redis 8.0.2 ACL instance (16 MiB maxmemory,
no persistence): Mac VM/native AOT both passed wrong credentials, idle without
disconnect, exact Unicode and NUL/non-UTF8 binary, empty bulk, queued message
before unsubscribe ACK, no subscriber after close, slow-reader oversized
message cap, explicit fresh reconnect/no replay, and deadline-token close.
Ten local TCP peer modes test malformed ACK/count/channel, partial deadline,
oversize, unexpected ACK, split binary/interleaved control, absent unsubscribe
ACK, idle and partial cancellation. Strict package and consumer ownership,
one new test VM/native and adjacent actual AuthTransaction VM/native pass.
Compiler SHA-256 `92faf8a68973c2c1338402b30b0ddc1ccd9add0aa677f4eb79cd293243945b74`.
`integration/RunSubscription.sh` owns and removes its process, ACL and scratch;
no existing service modified. No remote/TLS, Linux/WBC, Redis Cluster,
durability or production acceptance claim.

### Bounded binary publisher

`RedisClient.PublishBytesBounded(channel,payload,timeoutMs)` sends PUBLISH as
an exact RESP2 array on a separate idle ordinary single-owner connection.
No conversion of binary payload to text; header/payload/CRLF share one monotonic
deadline (1–60000 ms), UTF-8 channel 1–1024 bytes, total request ≤1 MiB and
configured reply cap. Only one canonical nonnegative integer response is
accepted as `BinaryPublishResult.Subscribers`. This counts matching subscriber
connections at the broker, not delivery, durability or acknowledgment from
game processes. A valid server error returns fixed `server_error` with
`ServerError=true`, no raw detail; the synchronized connection remains usable.
Local rejection sends nothing. After attempted dispatch, malformed/oversized/
timed-out/lost response or write failure closes and marks `UnknownOutcome=true`;
never replay automatically. Do not use in MULTI, subscription or altered reply
mode. Pair with the dedicated subscriber above.

Actual disposable local Redis8.0.2 ACL Mac VM/native verified public binary
PUBLISH to public dedicated Receive (NUL/non-UTF8, empty payload), subscriber
counts 1 and 0, ACL denial known+redacted then subsequent accepted dispatch;
previous subscription lifecycle including token cancellation still passed.
One focused strict VM/native test covers nine local TCP peer modes, exact
raw wire, integer canonical/overflow/wrong kind, fixed server error, partial
deadline/closed peer, and zero writes on invalid/overcap prevalidation.
Compiler SHA-256 `a07d69617215e8ba6902e0a78f96b1e49d2690b4ef3b164448dd558963137a06`.
No existing Redis touched, no TLS/cluster/durable delivery/cross-platform claim.

### Bounded exact multi-channel subscription

`ConnectLocalSubscribedMany(address,username,password,channels,timeoutMs,frameLimit)`
owns a snapshot of 1–64 unique UTF-8 channels (1–1024 bytes each). One exact
SUBSCRIBE command, with ACK channel order and growing count 1..N validated
under the same connect/AUTH/admission deadline. A malformed or unexpected
message before complete admission fails closed rather than silently queuing
or dropping it. `ConnectLocalSubscribed` remains the one-channel wrapper.
`ActiveCount()` and `IsSubscribed(channel)` inspect the confirmed active set;
the compatibility `Channel` field is the single remaining channel or empty
for multi-channel/closed. Read only state, do not mutate owned fields.

`BeginUnsubscribeChannels(channels,timeoutMs)` validates an exact unique
subset of active channels, sends once in caller order and confirms each ACK
with exact decreasing remaining count. During this pending control, messages
for still-active channels (including a pending channel before its ACK) are
delivered in wire order. Each intermediate or partial ACK emits
`unsubscribed_channel` and its channel; after the final subset ACK, State is
`subscribed` if channels remain. For complete unsubscribe the final ACK
emits `unsubscribed` and closes. `BeginUnsubscribe` targets the entire
remaining set. No second concurrent control, re-subscribe on the same owner,
pattern channels or ordinary commands. A late message for a removed channel,
wrong ACK identity/count/ordering, malformed frame, deadline or cancellation
closes every remaining subscription. No replay/background queue or durability.

Actual PID-verified disposable local Redis8.0.2 ACL Mac VM/native AOT:
three-channel exact ordered publish/receive (binary), caller list snapshot,
partial unsubscribe b/a with ordered queued messages and control ACKs, c
still active, removed publish count zero, and actual 64-channel admission/
binary message/final 64 exact unsubscribe ACKs. Existing single-channel
binary PUBLISH/Receive, cap, cancellation, reconnect and ACL denial also
passed in the same tiny fixture. One new focused VM/native test covers eight
TCP peer modes (wrong admission ACK/count, message during admission, unknown
channel, wrong partial ACK count/order, late removed message, cancellation
after partial ACK); adjacent single-channel test passes both. Strict package
and consumer, compiler SHA-256
`0f590264dd981e5ed89134564013dd07202814c3530a22d99e8da4943820d84b`.
Owned process/ACL/scratch removed; no existing service changed, remote/TLS,
cluster/failover, durable delivery or Linux/WBC production claim.

### Fixed bounded job operation bridge

`RedisClient.TryJobOperation(namespace,capacity,maxAttempts,operation,id,data,delay,token,timeoutMs)` is the transport capability for the optional `wang-jobs/redis` package. Prefer that package's typed queue API. One canonical private Lua script, exactly seven reserved keys derived from the validated namespace, six allowlisted operations, strict local arity/value validation, 64 KiB request/reply ceilings, 32 reply nodes and a single 1–60,000 ms monotonic dispatch deadline. No user-controlled script or keys; no new arbitrary EVAL API. Use an idle single-owner ordinary connection, optionally from `ConnectLocalAuthenticated` (explicit trusted localhost only); not inside MULTI, subscription, or altered reply mode. `JobScriptResult` distinguishes local rejection (no dispatch) from attempted dispatch uncertainty. Any server script error, malformed RESP or deadline closes and returns redacted `UnknownOutcome=true`; script errors may occur after mutation. Never automatically retry. The queue wrapper additionally validates operation-specific reply shape and state semantics.

Focused actual Mac arm64 strict ownership, VM/native tests 3/3 each, and disposable PID-verified local Redis 8.0.2 ACL VM/native integration passed: wrong authentication rejected, exact fixed lifecycle, conflict/empty, UTF-8 payload and fencing token, ACL denial outside permitted namespace unknown/closed, independent permitted session still usable. `WANG_GATE_COMPILER=<frozen wang> integration/RunJobScriptAcl.sh` isolates process, ACL, namespace and files; no existing service or database touched. Compiler SHA-256 `79251bf5f36cb1ff54f16182f518d38103c456a23763c7a124bf640db4c7e2b2`. No TLS, remote auth, cluster, persistence/HA or exactly-once claim.

### Bounded opaque session storage

`CreateSession(namespace,token,payload,ttlMs,timeoutMs)`, `ReadSession`, `RevokeSession`, and `RotateSession(namespace,oldToken,newToken,maximumTtlMs,timeoutMs)` are fixed single-primary atomic storage operations. Supply a fresh caller-generated CSPRNG token of exactly 32 bytes encoded as 64 lowercase hex characters; the library validates the format, not its entropy. Only the SHA-256 digest of the decoded bearer is used in Redis key `namespace:session:<digest>`; raw token never appears on the Redis wire. Do not place tokens in payloads, logs or URLs. Namespace 1–96 safe ASCII identifier bytes, payload valid UTF-8 ≤16KiB, TTL 1ms–7days, timeout 1–60s; 32KiB request/reply and 8 reply nodes. Use the explicit trusted localhost ACL connection and idle single owner, not MULTI/subscription or altered reply mode. No arbitrary caller script.

Create uses SET NX with bounded expiration, conflict never overwrites. Read returns `Ok=true, Found=true, Code="found"` and exact payload/remaining TTL only for a live bounded record; empty payload distinct from missing. Revoke removes the record (missing/revoked known). Rotate rejects equal tokens or a collision, preserves the payload and never extends remaining TTL; exactly one concurrent rotation can win the old key. It invalidates old before creating new, so a server error after DEL cannot keep both credentials valid. No automatic retry; after attempted dispatch any transport/server/script/malformed/suspicious record error is redacted, unknown and closes. The caller must reconcile/revoke as appropriate and freshly authenticate rather than replay. Never treat an uncertain state as authenticated. A found record is storage state, not an authorization decision: external login, secure cookie/session fixation/CSRF policy, entropy source, privilege changes and revocation across failover remain caller responsibilities. Plaintext transport is trusted loopback only. No cluster/durable/exactly-once guarantee.

Actual Mac arm64 strict owner and focused VM/native tests 2/2 each (five peer modes, raw bearer absent, canonical digest, invalid requests no writes, malformed/timeout/error no replay). `WANG_GATE_COMPILER=<frozen wang> integration/RunSessionStoreAcl.sh`: disposable PID-verified Redis 8.0.2 loopback 16MiB/no persistence, separate ACL users, fresh synthetic CSPRNG tokens; both VM and native passed two competing rotations exactly one winner, non-extending TTL, empty/expired distinct, revocation, wrong auth, deliberate SET-denied after old DEL (both keys absent, unknown/closed), non-expiring corrupted record rejection and namespace denial. No existing database touched; owned process and scratch removed. Compiler SHA256 `79251bf5f36cb1ff54f16182f518d38103c456a23763c7a124bf640db4c7e2b2`.

### Distributed fixed-window quota

`ConsumeFixedWindowQuota(namespace,subject,limit,windowMs,cost,timeoutMs)` uses one fixed atomic script and Redis server TIME, no local clock/implicit script. Redis 7+ is required for exact absolute `PEXPIRETIME`/`PEXPIREAT` validation. Namespace 1–96, subject 1–128 ASCII identifier bytes; use application opaque subject identities, not secrets. The key is namespace plus SHA-256 of unambiguous length-prefixed namespace/subject; raw subject does not appear on the wire, but low-entropy digests are not anonymity. Limit 1–1,000,000 integer units, cost 1–limit, window 1ms–24h, timeout 1–60s; request 8KiB, reply 1KiB/8 nodes. Config must agree for existing subject/window; mismatch denies without debit. Atomic admitted costs increment usage while denied requests leave it unchanged. `Ok=true, Allowed` is a known quota decision; `Remaining`, `ResetAfterMs` and denied-only `RetryAfterMs` are server-relative milliseconds/units, not transport timestamps. Closed/local reject known; malformed/corrupt/partial server-write error or attempted dispatch timeout is redacted unknown and closes. Fail closed; do not replay or manipulate reserved backing keys. Fixed-window boundaries permit bursts across adjacent windows; this is not a smooth token bucket or global concurrency cap. Server clock/failover, eviction, persistence, ACL and availability are deployment responsibilities, not cross-primary guarantees. Plaintext auth only trusted loopback. No arbitrary Lua or exactly-once guarantee.

Actual Mac arm64 strict owner, focused VM/native 2/2 each (eight synthetic TCP modes including invalid arguments/no writes, digest key, remaining/reset consistency, known config mismatch and redacted unknown/deadline no replay). `WANG_GATE_COMPILER=<frozen wang> integration/RunFixedWindowQuotaAcl.sh` actual disposable PID-verified Redis8.0.2 ACL (16 MiB/no persistence/loopback), VM/native: four independently authenticated workers, 3 cost-3 successes and one denied after initial cost1 with limit10; exact remaining sequence6/3/0, actual used10, denied no debit, config conflict, distinct scoped subjects, short window rollover, wrong auth; deliberate expiry-denied after HSET persistent corrupt state rejected and connection closed, outside namespace denied redacted. Existing Redis untouched; owned process and scratch removed. Compiler SHA256 `79251bf5f36cb1ff54f16182f518d38103c456a23763c7a124bf640db4c7e2b2`.

### Preferred bounded named lease and exact fencing

`AcquireNamedLease(namespace,subject,ownerToken,ttlMs,timeoutMs)`, `RenewNamedLease(namespace,subject,ownerToken,fence,ttlMs,timeoutMs)` and `ReleaseNamedLease(namespace,subject,ownerToken,fence,timeoutMs)` are the preferred distributed single-primary mutex APIs over the legacy raw-key `AcquireLease` family. Use a caller-generated CSPRNG 32-byte owner token encoded exactly 64 lowercase hex; the owner digest SHA-256 only reaches Redis, never raw token. Namespace 1–96 and subject 1–128 safe ASCII identifier bytes, two derived scoped keys for persistent metadata/fence and expiring active lease. TTL 1ms–24h and dispatch deadline 1–60s, 8KiB request/1KiB reply, eight nodes, one fixed script. Redis 7+ required for absolute `PEXPIRETIME`/`PEXPIREAT`; TIME and persistent meta TTL checks are server-side. No arbitrary scripts or caller-selected backing keys.

Fencing is exact positive **uint64 decimal text** `1..18446744073709551615`, incremented digit-by-digit without Lua numeric conversion. Do not parse it as signed int64 or float; compare by digit length then lexical within the same scope. Counter persists after release/expiry, never wraps, skips a value safely if subsequent lease creation fails; exhaustion is explicit known denial. A caller must enforce fencing on downstream writes; Redis lease alone cannot stop expired work. Busy returns known no acquisition/remaining milliseconds, not another owner's token/fence. Renew/release require both current digest and exact current fence; same owner token reused after expiry cannot mutate old fence. Renew never shortens absolute expiry. A missing/stale/shortening refusal is known; malformed/corrupt/server-script/transport uncertainty after dispatch is redacted and closes. Never replay automatically; explicitly reconcile before a new owner attempt. Caller must secure Redis and disable eviction/reset of reserved keys, configure persistence/replication separately (loss of both keys can reset history, failover clocks/data can differ). No distributed quorum, exactly-once, cluster, crash-durability or remote TLS promise. Auth is explicit trusted loopback ACL only. Legacy raw-key APIs are retained for compatibility but do not provide this bounded/hashed/fence-match contract.

Actual Mac arm64 strict ownership, affected VM/native tests 2/2 each (seven mock TCP modes, exact max uint64/overflow, digest-only raw wire, timeout+unknown/no replay). `WANG_GATE_COMPILER=<frozen wang> integration/RunNamedLeaseAcl.sh` disposable PID-verified local Redis8.0.2 ACL VM/native both: two concurrent authenticated distinct owner workers exactly one wins, same-owner token reused after expiry old fence cannot revoke/renew, nonshortening renewal, >2^53 and max uint64 exact with exhaustion/no wrap, partial counter write then ACL-denied SET skips fence without reuse, corrupt counter/namespace access fail-closed, wrong auth. Fresh synthetic CSPRNG tokens, no existing Redis touched, owned process/scratch removed. Compiler SHA256 `0cf58e4e6eaface4b2efcdf5170d82c671f40d6db3d50ecd458b576900914248`.

### Request idempotency records (not an exactly-once executor)

`ReserveRequest(namespace,requestKey,fingerprint,ownerToken,pendingTtlMs,timeoutMs)`, `InspectRequest(namespace,requestKey,fingerprint,timeoutMs)` and `CompleteRequest(namespace,requestKey,fingerprint,ownerToken,fence,result,completedTtlMs,timeoutMs)` use one fixed single-primary Redis script. Application supplies the SHA256 fingerprint of its canonical request (exact 64 lowercase hex) and a fresh CSPRNG 32-byte owner token (same hex format); raw owner never sent, only SHA256 of decoded token. Namespace 1–96 and request key 1–128 safe ASCII identifier bytes; actual key derived with unambiguous scoped digest. One persistent exact uint64 decimal fence counter per namespace (same digit-increment helper as named leases) and TTL-bounded per-key record. Never reset/evict/manipulate scoped backing keys. Do not store secrets in fingerprints/results; hex is encoding, not encryption.

Reserve newly creates `Pending` with `Reserved=true`, exact fence and TTL; a competing or repeated same-fingerprint reserve reports `pending` without a new fence/work grant. Different fingerprint while retained is conflict; completed same-fingerprint reports `Completed=true` and cached `Result:bytes` (empty result differs from absent). Complete is compare-and-set of current unexpired Pending, exact fingerprint, owner digest and fence. Repeated completion with same owner/fence/result after success is read-only and does not extend TTL; mismatched result or stale owner/fence refused. Inspect is read-only reconciliation and never reserves. Pending TTL 1ms–24h, completed TTL 1ms–7d, result ≤16KiB including arbitrary NUL/non-UTF8 bytes (canonical lower-hex storage and RESP wire can use 2x result size), request/reply 64KiB/8 nodes, explicit 1–60s dispatch deadline including final bounded response validation. Redis7+ absolute expiry checked against record metadata. Expired key may allow a *new explicit* reservation with higher namespace fence; expiration does not prove external effects did not execute. Unknown after attempted dispatch, malformed, corrupt or server-script partial writes redacts error and closes; never auto replay. Reconcile via explicit fresh connection and Inspect, coordinate external transaction/downstream fencing, use caller-defined recovery policy. No exactly-once, remote TLS/cluster, failover or crash-persistence guarantee; trusted loopback ACL only.

Actual Mac arm64 strict owner and affected VM/native2/2 (eight TCP peer modes incl. full uint64, empty/binary, raw owner/id absent, malformed/timeout/server-redacted no replay). `WANG_GATE_COMPILER=<frozen wang> integration/RunIdempotencyStoreAcl.sh` disposable PID-verified Redis8.0.2 local ACL VM/native actual two simultaneous owners exactly one reservation, pending/repeated reserve, fingerprint mismatch, stale owner/fence (incl. same owner after expiration), completed exact binary cached data and empty result, completed retry no TTL extension and result conflict, >2^53 fence, actual max16KiB binary result including nonUTF8/NUL, wrong auth, partial Pending and Completed state writes then expiry ACL denial both corrupt fail-closed without cached result, unknown namespace rejection. Fixture uses explicit longer 10s deadline for VM max-cap data (1s was insufficient); no performance claim. Previous named lease Lua bytes unchanged after shared exact-fence helper extraction. Compiler SHA256 `0cf58e4e6eaface4b2efcdf5170d82c671f40d6db3d50ecd458b576900914248`; owned process/scratch cleaned, no existing DB changed.

### Bounded binary Streams consumer groups

Redis 7+ fixed typed RESP2 commands for at-least-once game/backend event delivery on an explicit trusted-localhost ACL connection (one idle owner). Namespace 1–96 and stream/group/consumer 1–128 safe ASCII identifier bytes; stream key derived from unambiguous scoped digest. Reserve the stream for this package's single `payload` field schema; other fields are refused rather than silently misread. No arbitrary command/script endpoint added.

- `AddStreamBinary(namespace,stream,payload,timeoutMs)` XADD auto ID, raw bytes ≤16KiB (NUL/non-UTF8/empty preserved without hex). Returns exact canonical uint64 decimal `ms-seq` ID; no automatic trim/retention deletion.
- `CreateStreamGroup(namespace,stream,group,fromBeginning,timeoutMs)` XGROUP CREATE MKSTREAM, explicit beginning `0` or new-only `$`; `already_exists` is known and does not reset existing cursor.
- `ReadStreamGroup(namespace,stream,group,consumer,count,blockMs,timeoutMs)` XREADGROUP new entries only (`>`), COUNT 1–32, optional bounded BLOCK with `0` meaning omit (never infinite BLOCK 0); `blockMs < timeoutMs`, timeout 1–60s. A complete null array is known `empty`; timeout/partial/malformed reply after dispatch is unknown (may have assigned pending entries). Binary messages ordered by exact IDs, bounded aggregate reply ≤1MiB and configured connection cap. No NOACK.
- `AckStream(namespace,stream,group,ids,timeoutMs)` explicit XACK unique canonical nonzero ID list 1–64, exact acknowledged count; no implicit ack. Redis XACK is group-level, not owner/fence CAS; a stale worker can acknowledge a reclaimed ID. Callers must coordinate work/idempotency/fencing before ack, not assume consumer ownership guarantees.
- `AutoClaimStream(namespace,stream,group,consumer,minimumIdleMs,startId,count,timeoutMs)` XAUTOCLAIM, idle 1ms–24h, cursor exact `0-0` or nonzero ID, COUNT1–32; explicit returned next cursor, claimed payloads, and up to 10*count deleted pending IDs (external trimming/deletion loss). Iterate cursor explicitly; use sufficiently conservative idle threshold; only user policy decides replay/recovery. No silent loss or auto trim.

Known missing group redacted; otherwise attempted-dispatch transport/server/protocol uncertainty closes the owner and returns no partial result. No automatic replay, reconnect, acknowledgment or hidden retry. Retention, PEL backlog, eviction, persistence, failover, consumer liveness and downstream idempotency are deployment/application responsibilities; bounded wire/read is not total broker storage cap. No exactly-once delivery, cluster, remote TLS or crash-durability claim.

Actual Mac arm64 strict package/consumer + focused VM/native4/4 (raw XADD wire, eight read peer modes, malformed IDs/fields/key/size, binary payload, timeout/no replay, deleted overlap reject). `WANG_GATE_COMPILER=<frozen wang> integration/RunStreamsAcl.sh` actual PID-verified disposable Redis8.0.2 ACL VM/native: group beginning/new-only/existing, binary NUL/nonUTF8/empty and full 16KiB, new delivery competition exactly one consumer receives one event, independently checked XPENDING counts, explicit ACK and duplicate ACK0, idle reclaim and deliberately deleted pending ID, bounded empty BLOCK and known missing group, wrong auth/namespace denial close. No existing service touched; owned process and scratch removed. Compiler SHA256 `c9920faadccf02bb16526f75d3e7483bac4bf053b89dbb042debaea0174c9652`.

## Explicit OS entropy

For current verified desktop Wang, obtain every fresh opaque token/lease owner/idempotency owner with `Crypto.SecureRandomBytes(32)`; check Result before converting successful raw bytes to lowercase `Crypto.HexEncode` (64 characters). Failure is pre-dispatch, not an automatic operation retry. The storage API still accepts explicit tokens, does not log/generate them internally or grant authorization; never use UUID or seeded Random as a bearer. See [core entropy contract](https://github.com/neko233-com/wang-mig/blob/777b493dca33bd14e4bc3f81f96747f24d2e8d26/docs/secure-random.md).

### Common bounded operation wire

`TrustedRedisWireFactory.Open(absoluteDeadline)` supplies a fresh independent
owned wire; the engine borrows the factory only during admission and applies
fixed AUTH with the same absolute deadline. This generic embedding boundary
is **not** certificate/remote verification. `ConnectOnTrustedWire` reuses the
exact existing bounded pipeline/transaction/fixed job/session/quota/lease/
idempotency/Streams/binary publish implementations and RESP parser, no user
script path newly exposed. Legacy raw `TryCommand` explicitly refuses on a
wire-backed owner; local plaintext and dedicated subscription/cancellation
remain separate. Each operation has existing byte/node/deadline caps; unknown
closes, no implicit retry or reconnect. New mock exact AUTH + pipeline/no
replay1/1 and 33 directly affected prior local tests each VM/native stock0;
strict ownership. No TLS verification claim at this root boundary.

Wire-backed pipeline/transaction replies preserve ordered result types and
known server-error distinction but replace top-level server error detail with
fixed `server_error`; legacy explicitly local parser preserves historical
server error text. Never log credential or request/response values. Targeted
new mock and legacy parser/pipeline14 tests each VM/native stock0 passed.

Optional [verified TLS child](tls/README.md) uses explicit compiler-owned stock0 raw TLS/no-ALPN, independent trust and mandatory verification before AUTH. Private bounded operation owner; legacy plaintext/subscription separate, no downgrade or replay. Source preflight plus actual official stock0 cold two-row installed TLS-only cached Redis7.4.12 and independent synthetic negative7/7 passed. Exact pipeline/transaction/binary Streams/ACK/publish/ACL, counter/text/one stream/zero PEL independent receipt. No user DB, physical x64 claim or TLS PubSub.

## Canonical source migration / 规范源码

Use `Redis` as code-visible alias, `src/Lib.wang` exact entry, and `RedisTls` for optional TLS child. Git origins and subdir are unchanged; lock one reviewed same-source commit. CWANG=0 Mac primary development compiler b7c9c8a64b3e: root strict ownership clean, local synthetic VM 34/34, optional TLS local same-candidate graph strict ownership clean (4 modules, 239 functions, 38 structs). No live Redis, current TLS peer or new platform claim for this source migration. Historical exact TLS-only peer receipts below/child README remain version-scoped.
