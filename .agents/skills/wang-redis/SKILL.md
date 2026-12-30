---
name: wang-redis
description: "Use bounded RESP2 local auth, Redis pipelines, checked transactions and single-primary coordination."
---

# wang-redis

Use the exact package API, not a guessed standard-library equivalent.

- Package: `wang-redis`, manifest version `0.1.0`, entry `src/Lib.wang`.
- Source revision: `12e245c2157366ceee25e6de001748e82aaf1411` (reviewed source, not a release tag).
- Catalog source evidence: `577a8a657def6bc3d5d4efb11ad8da601aca0b9b` (historical proof may differ from the source revision).
- Declared dependency aliases: none. Preserve a checked lock and the configured shared cache.
- Read `wang.toml`, `src/Lib.wang`, and `README.md` before implementing a consumer; exact signatures and limitations live there. Relative imports are case-sensitive.
- For a new consumer, the named-ref descriptor is `Redis = { git = "https://github.com/neko233-com/wang-redis", branch = "main" }` under `[dependencies]`. Verify the resolved commit against the source you reviewed and retain its exact lock. Import with `import Redis;`. Do not silently update an existing lock.

## Choose the API

`Connect`, `TryCommand`, `TryPipeline`, `AcquireLease`, `ClaimOnce`, `Close`, `ConnectLocalAuthenticated`, `TryTransaction`, `ConnectLocalSubscribed`, `Receive`, `ReceiveWithCancellation`, `BeginUnsubscribe`, `PublishBytesBounded`, `ConnectLocalSubscribedMany`, `BeginUnsubscribeChannels`, `ActiveCount`, `IsSubscribed`, `TryJobOperation`, `CreateSession`, `ReadSession`, `RevokeSession`, `RotateSession`, `ConsumeFixedWindowQuota`, `AcquireNamedLease`, `RenewNamedLease`, `ReleaseNamedLease`, `ReserveRequest`, `InspectRequest`, `CompleteRequest`, `AddStreamBinary`, `CreateStreamGroup`, `ReadStreamGroup`, `AckStream`, `AutoClaimStream`

- Use one RedisClient owner per socket. TryPipeline prevalidates its allowlisted single-response commands and returns ordered replies including server errors.
- Check UnknownOutcome before recovery; return/close the connection on transport failure. Use fixed synthetic keys for disposable tests.
- ConnectLocalAuthenticated requires canonical 127.0.0.1:port and explicit credentials; do not log or expose credentials. TryTransaction validates queue before EXEC; inspect every reply including runtime command errors, WATCH abort and UnknownOutcome, never automatically retry. Use integration/RunAuthTransaction.sh with only disposable local Redis.
- Use ConnectLocalSubscribed for a separate single-channel subscriber; Receive or ReceiveWithCancellation returns one bounded binary Payload with Utf8 flag, idle distinct from partial frame/timeout. BeginUnsubscribe then continue receiving until exact ACK, including queued messages, or close explicitly. Run integration/RunSubscription.sh only against its own disposable ACL Redis.
- Use PublishBytesBounded on a separate idle ordinary socket; raw binary payload and canonical nonnegative subscriber count, known server error redacted, uncertainty closes. Subscriber count is not acknowledgment; never replay automatically.
- Use ConnectLocalSubscribedMany for an owned snapshot of 1–64 exact channels and checked admission ACKs. BeginUnsubscribeChannels validates a unique active subset; Receive yields messages before each ACK, unsubscribed_channel for partial ACK and unsubscribed for final complete close. Observe State/ActiveCount/IsSubscribed; never mutate owned fields or replay.
- TryJobOperation is the fixed bounded queue transport used by wang-jobs/redis; prefer that typed wrapper. Exactly seven namespace keys and six operations; no arbitrary script. Unknown after dispatch closes and is never replayed. Use integration/RunJobScriptAcl.sh only with its disposable Redis.
- Opaque sessions require caller CSPRNG 32-byte lower-hex tokens; SHA256 decoded digest only on Redis keys. Bounded create/read/revoke/rotate; verify read Ok+Found+Code=found before applying external auth policy. Rotation invalidates old first, preserves remaining TTL, uncertain closes, never replay. Use integration/RunSessionStoreAcl.sh only disposable local ACL Redis.
- ConsumeFixedWindowQuota uses Redis7+ server TIME and exact absolute window expiry, bounded integer cost, fixed scoped digest key. Check Ok and Allowed, use denied RetryAfterMs, fail closed on policy mismatch/unknown, never replay or touch reserved keys. Run integration/RunFixedWindowQuotaAcl.sh only disposable local Redis.
- Prefer bounded named lease over legacy AcquireLease raw-key family: caller CSPRNG32B lower-hex owner digest only, derived reserved scope, exact uint64 decimal fence string (length then lex compare, never int64/float), renew/release require owner+fence, nonshortening expiry and explicit exhaustion. Unknown closes/no replay, enforce fencing downstream. Run integration/RunNamedLeaseAcl.sh only disposable local ACL Redis.
- Request idempotency fixed reserve/inspect/complete uses canonical SHA256 fingerprint, CSPRNG32B owner digest and exact uint64 fence; only Reserved grants work, Pending no new work and Completed cached bytes (16KiB cap, 2x hex). Inspect read-only reconciliation; compare-and-set completion current matching owner/fence, expired new explicit reservation not proof of prior effects. Never replay unknown, use integration/RunIdempotencyStoreAcl.sh disposable local ACL Redis.
- Redis7+ Streams single payload field reserved stream: AddStreamBinary raw ≤16KiB, CreateStreamGroup explicit beginning/new-only, ReadStreamGroup new COUNT1–32 finite BLOCK (0 omit), AckStream explicit unique IDs, AutoClaimStream bounded idle/cursor and deleted pending IDs; reconcile unknown PEL, never replay/auto trim/ack. Run integration/RunStreamsAcl.sh only disposable local ACL Redis.
- On verified desktop Wang core777b493d generate each fresh session/lease/idempotency owner token explicitly Crypto.SecureRandomBytes(32), check Result then Crypto.HexEncode (64 lowercase hex), entropy error before dispatch. Do not use UUID/seeded Random or automatically retry an attempted operation.

## Boundaries

- Root local transport remains plaintext; use the explicit optional verified tls child for its supported scope. No automatic replay or cluster/failover guarantee. Pipeline transport uncertainty is not exactly-once delivery.
- Plaintext AUTH only explicit trusted localhost; no TLS/remote auth. MULTI/EXEC has no execution-error rollback or exactly-once guarantee; before EXEC failure sends no transactional writes, after attempt uncertainty must be reconciled.
- Subscription is non-durable, no replay or automatic reconnect; slow reader, malformed/oversized/partial frame and token cancellation fail closed. 1–64 exact channels with partial unsubscribe, no pattern/RESP3/TLS or same-owner re-subscribe.
- Session storage is not authentication/cookie/CSRF policy, no token entropy generation, remote TLS or cluster/failover guarantee. Never expose raw bearer or payload secrets.
- Fixed window permits boundary bursts, not smooth token bucket or cross-primary quota. Redis eviction/failover/clock/durability are deployment constraints.
- Persistent counter must not be evicted/reset; single-primary scope, no quorum/exactly-once/failover/crash durability. Legacy raw-key lease does not provide bounded hashed owner/fence match.
- Idempotency storage is not an exactly-once executor; caller manages external transaction/fencing/reconciliation; preserve namespace counter and TTL, no secrets in result/logs, hex not encryption.
- Streams at-least-once only, XACK group-level not owner fence CAS, external trim may delete pending, retention/storage/consumer liveness and downstream idempotency/fencing caller responsibilities. No automatic retry or cluster/durable guarantee.

## Local validation

- Start with `wang check .`; run only the affected existing test group(s): `tests/BinaryPublish.test.wang`, `tests/FixedWindowQuota.test.wang`, `tests/IdempotencyStore.test.wang`, `tests/JobScript.test.wang`, `tests/MultiSubscription.test.wang`, `tests/NamedLease.test.wang`, `tests/Redis.test.wang`, `tests/SessionStore.test.wang`, `tests/Streams.test.wang`, `tests/Subscription.test.wang`, `tests/Transaction.test.wang`.
- Example from repo root: `wang test tests/BinaryPublish.test.wang --strict -j 1` and `wang test tests/BinaryPublish.test.wang --strict --native -j 1`. These are commands, not new verification receipts. Use only the changed test group during development; use explicit synthetic/local service fixtures and remove only owned scratch processes/files.
- If the checked compiler or dependency rejects older syntax, migrate intentionally with tests; never disable ownership to hide a diagnostic. Do not claim TLS, live service, platform or production acceptance beyond actual evidence.

- Current bounded root factory source576630df, generic fresh owned wire not identity proof; same bounded engine, wire server_error redacted. Actual optional stock0 TLS child cached Redis7.4.12 private loopback and synthetic7/7 proof, exact installed lock972e85f0; see tls child skill. No raw command/automatic replay or TLS subscriber; local legacy explicitly separate.

- Canonical current root source actual CWANG=0 b7c9c8a64b3e strict ownership and VM 34/34 local synthetic; no current live/server/native claim.
