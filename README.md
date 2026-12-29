# wang-redis

English | [简体中文](README-CN.md)

A synchronous RESP2 Redis client written in Wang, using native TCP byte buffers
and a shared bounded streaming/offline parser. One caller per connection.

## Supported

- Connect / ConnectUrl; PING, SELECT, GET/SET/SET EX/DEL/EXISTS/INCR
- HASH, LIST and PUBLISH command helpers; `Command` for ordinary string arguments
- `TryCommand` returns structured success, top-level Redis errors and explicit
  protocol errors; valid server errors do not discard a synchronized connection
- `RespDecodeChecked` parses exactly one complete offline reply, preserving
  null versus empty values; validates CRLF, signed integers, UTF-8 and bounds
- `AdoptSocket` transfers an open TCP connection to the client with custom
  receive cap and socket timeout. Default cap 16 MiB; line limit 8 KiB,
  nesting depth 32, 4096 total reply nodes.
- Bounded length before allocation and full reads/writes. Protocol failures
  close the connection; repeated `Close` is harmless.

```wang
import redis;
fn main() {
    var client = redis.Connect("127.0.0.1", 6379);
    Io.Println(client.Ping());
    client.Set("player:1", "Neko");
    Io.Println(client.Get("player:1"));
    client.Close();
}
```

## Limits

Plain TCP only; use a trusted local development server. AUTH is a plaintext
command helper, no TLS or credential protection. Do not send credentials over
untrusted networks. Invalid UTF-8 binary replies explicitly fail rather than
being silently replaced; binary value APIs, RESP3, Cluster, Sentinel, Pub/Sub
receive loops, transactions, pipelining, Lua and pooling remain outside this
implementation. Nested error items fail the reply rather than being converted
to ambiguous strings. `Command` retains trap-style error semantics; Net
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
var lease = redis.AcquireLease(client, "game:player:lease", "game:player:fence", owner, 30000);
if (lease.Ok && lease.Acquired) {
    // Downstream write must reject fencing values lower than its last accepted value.
    // ...
    var released = redis.ReleaseLease(client, "game:player:lease", owner);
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
