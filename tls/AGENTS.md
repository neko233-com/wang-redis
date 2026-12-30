# wang-redis-tls

Read `.agents/skills/wang-redis-tls/SKILL.md`. Mandatory verified TLS before AUTH, operation-only bounded root engine, no raw socket/client, credential logs, plaintext fallback or replay. Disposable synthetic local acceptance only.

<!-- wang-cwang-policy:v2 -->
## Native dependency policy

- Default validation and final acceptance for every official Wang library/feature, including optional TLS, H2, H3 and QUIC, require explicit `CWANG=0` with compiler-shipped verified target providers. No user-installed external archive, native library or C toolchain for official features. Prefer only affected VM/WBC or supported stock native tests.
- Never silently set `CWANG=1` or retry using a hosted toolchain after a stock failure. Unset transitional behavior or a link-only artifact is not proof of stock native execution. Report unsupported targets and actual gaps honestly.
- `CWANG=1` is restricted to an explicitly selected user-supplied foreign C ABI, dynamic library or external provider. Current official adapters that still need a separately supplied archive may have explicitly selected `CWANG=1` transitional compatibility receipts only; this is not final/default acceptance. Keep exact pins and do not broaden runtime/platform claims.
- This official optional native adapter must ultimately work in stock `CWANG=0` with compiler-owned target providers. Its current external-archive `CWANG=1` gate, if any, is transitional only; do not claim stock native, VM/WBC TLS or unstaged platforms until actually verified.
<!-- /wang-cwang-policy:v2 -->

- Code-visible dependency keys, module names and source import aliases must be PascalCase; preserve exact Git origins, subdirectories and checked pin identities. No retired aliases.
