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
Actual exact cold TLS acceptance pending. Do not claim every root capability
has been independently live-tested over TLS until specific receipts exist.

`scripts/RunNativeGate.sh` uses reviewed stock0 compiler and explicitly
reviewed independent peer/preparation, exact cached Redis7 ARM64 TLS-only
disposable localhost namespace plus amd64 target client and synthetic
independent wrong-trust/auth/uncertain peer. No host port/image pull/external
Redis, user data or credentials; cleanup only owned scratch/container.
