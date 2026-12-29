#!/usr/bin/env bash
# Actual local Redis ACL fixture only. No existing service or database touched.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
compiler="${WANG_GATE_COMPILER:-$(cd "${WANG_ROOT:-../wang}" && pwd)/target/debug/wang}"
scratch=$(mktemp -d /tmp/wang-redis-idempotency.XXXXXX)
pid=""
cleanup() {
  if [[ -n "$pid" ]] && jobs -pr | grep -qx "$pid"; then kill -TERM "$pid"; wait "$pid" || true; fi
  rm -rf "$scratch"
}
trap cleanup EXIT HUP INT TERM
cp -c "$compiler" "$scratch/wang"
port=$(python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()')
user=fixture
secret=$(openssl rand -hex 24)
printf 'user default off\nuser %s on >%s ~fixture:* +ping +info +eval +time +hget +hset +hlen +pttl +get +set +exists +pexpiretime +pexpireat +del\nuser restricted on >%s ~fixture:* +eval +time +hget +hset +hlen +pttl +get +exists +pexpiretime +del\n' "$user" "$secret" "$secret" > "$scratch/users.acl"
cat > "$scratch/redis.conf" <<CONF
bind 127.0.0.1
port $port
protected-mode yes
save ""
appendonly no
maxmemory 16mb
maxmemory-policy noeviction
dir $scratch
aclfile $scratch/users.acl
logfile $scratch/redis.log
CONF
redis-server "$scratch/redis.conf" & pid=$!
ready=false
for _ in $(seq 1 80); do
  kill -0 "$pid" 2>/dev/null || { echo 'disposable Redis failed to start' >&2; exit 1; }
  info=$(REDISCLI_AUTH="$secret" redis-cli --no-auth-warning --user "$user" -h 127.0.0.1 -p "$port" INFO server 2>/dev/null || true)
  if printf '%s\n' "$info" | tr -d '\r' | grep -qx "process_id:$pid"; then ready=true; break; fi
  sleep 0.05
done
[[ "$ready" == true ]] || { echo 'disposable Redis identity not verified' >&2; exit 1; }
redis-server --version | sed 's/ sha=.*//'
"$scratch/wang" check integration/IdempotencyStoreAcl.wang --ownership
"$scratch/wang" run integration/IdempotencyStoreAcl.wang -- "127.0.0.1:$port" "$secret" fixture:vm "$(openssl rand -hex 32)" "$(openssl rand -hex 32)"
"$scratch/wang" build-bin integration/IdempotencyStoreAcl.wang --no-plugins -o "$scratch/native"
"$scratch/native/wang-redis" "127.0.0.1:$port" "$secret" fixture:native "$(openssl rand -hex 32)" "$(openssl rand -hex 32)"
shasum -a 256 "$scratch/wang"
echo 'Redis request idempotency disposable ACL fixture verified in VM and native; owned process/data cleanup'
