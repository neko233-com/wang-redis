# wang-redis-tls

Optional verified raw TLS1.3 RESP2 connection, exact no-ALPN official
compiler-owned tlsraw provider. The root remains TLS-free and its local
plaintext/raw/subscriber APIs are explicit separate compatibility paths;
never downgrade or retry. No external archive, C toolchain or user provider.

`ConnectVerified(numericIpv4Port,trustedName,caDer,username,password,timeoutMs,limit)`
requires independently trusted endpoint/name, copied explicit DER CA,
1–60000ms total admission deadline, 1B–4MiB reply cap. Verify TLS before
fixed AUTH; no plaintext prelude. Credential is caller supplied and not
stored in endpoint or logged; no system trust, DNS, credential discovery,
cluster, mTLS, failover or reconnect. Private owned root client cannot be
accessed from checked external code.

Bounded pipeline/transaction allowlisted existing text commands, typed fixed
jobs/session/quota/lease/idempotency operations, binary Streams add/group/
read/ack/reclaim, binary publish, and explicit Close reuse one root engine.
Top-level wire server errors are fixed redacted code; no arbitrary command
or user EVAL, no subscription socket escape. Binary-safe lanes are Streams,
idempotency result and binary publish; text pipeline values remain UTF-8
with root null/empty distinction, no conversion of arbitrary binary.
All existing per-operation deadline/byte/node caps remain, secure root reply
cap≤4MiB. Partial/unknown closes where protocol defines; transactions before
attempted EXEC explicitly no mutation assumption, post-EXEC unknown. Never
replay automatically; no exactly-once/distributed durability claim.
No concurrent use or TLS PubSub/cancellation API yet.

Exact same-source v3 root/child two rows; reviewed public root source
`576630df15364aa86f94143d0d2e4ee4221e226e` has strict factory mock and
directly affected old local groups. Secure child source preflight strict
6/330/47, stock0 Linux amd64 link and external private client guard passed.
Actual exact cold TLS acceptance below. Do not claim every root capability
has been independently live-tested over TLS until specific receipts exist.

`scripts/RunNativeGate.sh` uses reviewed stock0 compiler and explicitly
reviewed independent peer/preparation, exact cached Redis7 ARM64 TLS-only
disposable localhost namespace plus amd64 target client and synthetic
independent wrong-trust/auth/uncertain peer. No host port/image pull/external
Redis, user data or credentials; cleanup only owned scratch/container.

## Actual official stock0 native receipt

Exact root/TLS source `1b482044bf4b1f1aa427778a4f9532ccef9f50a3`, two-row
v3 cold lock SHA256 `972e85f065a355f608e631205d24ddd8897550d142161d968dd256cd52714dab`
unchanged. Strict6/330/47; frozen Wang1.0.10 compiler SHA256
`f7ccb9242241c86021b59973947b904c161ef6453d13c1d9850f3309998db9c6`
(public core8b3b3140), clean HOME/Git-only PATH, Git network disabled
after acquisition, child CWANG0/empty PATH, no external archive/toolchain.
Static Linux amd64 ELF SHA256
`dbfa892cf76e9ec5442ab3b4fe648f3da26bdd0d79abcecc146da5471116d473`,
independent offline Go peer SHA256
`d4aadf8474826461bf8ccfed27bba358a419af7dd8096af5ab217630f50d6380`.

Actual disposable cached Redis7.4.12 ARM64 TLS1.3-only, loopback shared
dedicated network-none namespace, no host port/user DB or credentials.
AArch64 Kiri host, Redis 0.5CPU/128MiB and independent amd64 target guest
client1CPU/256MiB. Actual allowlisted pipeline and transaction, exact UTF8/
missing null, binary Streams create/add/read/ACK and publish, arbitrary
EVAL refused locally, ACL outside known server_error redacted versus
unknown-close. Independent Redis CLI exact counter2, UTF8 text, one stream
record/zero PEL. Independent synthetic TLS peer **7/7** wrong CA/name before
AUTH, wrong AUTH redacted, lost/malformed response, before/after EXEC
unknown semantics, no reconnect/replay. Owned server/client/scratch removed.
Fixed jobs/session/quota/lease/idempotency share the same engine and earlier
local targeted tests, but not separate live TLS operation receipts here.
No remote Redis, cluster/failover/persistence, TLS subscription, other
platforms, physical x64 throughput or exactly-once claim.

Canonical migration: use `RedisTls` and exact same-source `Redis` dependency with compiler-owned `TlsRaw`. Current CWANG=0 primary local root+child strict ownership clean; native/real Redis receipts above remain historical exact source results.

## Exact canonical installed source receipt

Exact public source12e245c2157366ceee25e6de001748e82aaf1411 two-row same-source v3 lock1189fb0b118c6d5d5f633efdc8e47cd5885aa6d134620fcecadec4cb14495bd4 strict retirement19f2689 5/240/38 ownership clean, b7c9 actual synthetic invalid TLS predispatch refusal and no uncertain result, no live Redis.
