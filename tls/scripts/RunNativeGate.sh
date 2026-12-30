#!/usr/bin/env bash
# Exact public same-snapshot graph, compiler-owned stock provider by default; no build
# of framework or TLS archive. Disposable credentials and local-only peer.
set -euo pipefail
umask 077
script_root="$(cd "$(dirname "$0")/.." && pwd)"
pin="${1:-}"
[[ "$pin" =~ ^[0-9a-f]{40}$ ]] || { echo "usage: $0 <reviewed Redis full commit>"; exit 2; }
: "${WANG_GATE_COMPILER:?set reviewed compiler absolute path}"
[[ "$WANG_GATE_COMPILER" == /* && -x "$WANG_GATE_COMPILER" ]] || { echo "need absolute executable reviewed compiler" >&2; exit 2; }
mode="${CWANG-0}"
[[ "$mode" == 0 ]] || { echo "official gate requires CWANG=0" >&2; exit 2; }
[[ -z "${WANG_TLS_STATIC_ARCHIVE+x}" && -z "${WANG_TLS_UNWIND_ARCHIVE+x}" ]] || { echo "stock0 rejects external TLS archives" >&2; exit 2; }
# Optional independent peer preparation is explicit, never a fallback.
prepare_peer="${WANG_GATE_PREPARE_PEER-0}"
case "$prepare_peer" in
 0) : "${WANG_GATE_PEER:?optional independent gate needs exact prebuilt Linux amd64 peer; maintainer may explicitly select WANG_GATE_PREPARE_PEER=1}"
    : "${WANG_GATE_PEER_SHA256:?set exact reviewed prebuilt peer SHA256}"
    [[ "$WANG_GATE_PEER" == /* && -f "$WANG_GATE_PEER" && -x "$WANG_GATE_PEER" && "$WANG_GATE_PEER_SHA256" =~ ^[0-9a-f]{64}$ ]] || exit 2
    [[ "$(shasum -a256 "$WANG_GATE_PEER" | cut -d' ' -f1)" == "$WANG_GATE_PEER_SHA256" ]] || { echo "independent peer hash mismatch" >&2; exit 2; };;
 1) [[ -z "${WANG_GATE_PEER+x}" && -z "${WANG_GATE_PEER_SHA256+x}" ]] || exit 2;;
 *) echo "invalid independent peer preparation mode" >&2; exit 2;;
esac
export CWANG=0 # Pure source acquisition/check never uses a hosted native compiler.
compiler_hash="$(shasum -a256 "$WANG_GATE_COMPILER")"
scratch=$(mktemp -d /tmp/wang-redis-tls-gate.XXXXXX)
server_id=""
cleanup(){ if [[ -n "$server_id" ]]; then docker --context kiri stop -t 2 "$server_id" >/dev/null 2>&1 || true; fi; rm -rf -- "$scratch"; }
trap cleanup EXIT
trap 'exit 130' HUP INT TERM
mkdir "$scratch/app" "$scratch/run" "$scratch/home" "$scratch/git-only"
# User permits external Git solely for exact package custody; no C toolchain in compiler PATH.
git_path="${WANG_GATE_GIT:-$(command -v git)}"
[[ "$git_path" == /* && -x "$git_path" ]] || { echo "configured Git unavailable" >&2; exit 2; }
ln -s "$git_path" "$scratch/git-only/git"
env -i PATH="$scratch/git-only" HOME="$scratch/home" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 git --version
shasum -a256 "$git_path"
export WANG_HOME="$scratch/cache" GIT_TERMINAL_PROMPT=0
cp "$script_root/tests/NativeGate.wang" "$scratch/app/Main.wang"
cat > "$scratch/app/wang.toml" <<'MANIFEST'
[package]
name = "wang-redis-tls-gate"
version = "0.1.0"
entry = "Main.wang"
[dependencies]
Redis = { git = "https://github.com/neko233-com/wang-redis", branch = "main" }
RedisTls = { git_package = { origin = "https://github.com/neko233-com/wang-redis", branch = "main", subdir = "tls" } }
MANIFEST
env -u WANG_TLS_STATIC_ARCHIVE -u WANG_TLS_UNWIND_ARCHIVE python3 -B - "$WANG_GATE_COMPILER" "$scratch/app" "$pin" <<'PY'
import os,signal,subprocess,sys,tomllib
compiler,app,pin=sys.argv[1:]
p=subprocess.Popen([compiler,"get",app,"--install","RedisTls","--commit",pin,"--reachable"],start_new_session=True)
try: code=p.wait(timeout=60)
except subprocess.TimeoutExpired:
 os.killpg(p.pid,signal.SIGKILL);p.wait();raise SystemExit(124)
if code:raise SystemExit(code)
with open(app+"/wang.lock","rb") as f: lock=tomllib.load(f)
rows={r["name"]:r for r in lock["packages"]}
assert lock["version"]==3 and set(rows)=={"Redis","RedisTls"}
assert all(rows[k]["commit"]==pin for k in ("Redis","RedisTls"))
assert rows["RedisTls"]["subdir"]=="tls"
assert all(rows[k]["git"]=="https://github.com/neko233-com/wang-redis" for k in ("Redis","RedisTls"))
PY
lock_hash="$(shasum -a256 "$scratch/app/wang.lock")"
printf "exact v3 lock %s\n" "$lock_hash"
# Only approved Git is on compiler PATH; after exact acquisition no Git network.
env -i CWANG=0 PATH="$scratch/git-only" HOME="$scratch/home" WANG_HOME="$scratch/cache" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 GIT_ALLOW_PROTOCOL=none "$WANG_GATE_COMPILER" check "$scratch/app" --ownership
env -i CWANG=0 PATH="$scratch/git-only" HOME="$scratch/home" WANG_HOME="$scratch/cache" GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0 GIT_ALLOW_PROTOCOL=none "$WANG_GATE_COMPILER" build-bin "$scratch/app" --backend native --no-plugins --target x86_64-unknown-linux-musl -o "$scratch/run/client"
[[ "$(shasum -a256 "$scratch/app/wang.lock")" == "$lock_hash" ]] || { echo "source lock changed during gate" >&2; exit 2; }
[[ "$(shasum -a256 "$WANG_GATE_COMPILER")" == "$compiler_hash" ]] || { echo "compiler changed during gate" >&2; exit 2; }
file "$scratch/run/client/wang-redis-tls-gate"
shasum -a256 "$WANG_GATE_COMPILER" "$scratch/run/client/wang-redis-tls-gate"
if [[ "$prepare_peer" == 1 ]]; then
 echo "MAINTAINER ONLY: preparing independent synthetic Go peer (no dependency downloads)" >&2
 GOOS=linux GOARCH=amd64 CGO_ENABLED=0 GOTOOLCHAIN=local GOPROXY=off GOSUMDB=off go build -o "$scratch/run/peer" "$script_root/tests/NativeGate.go"
else
 cp "$WANG_GATE_PEER" "$scratch/run/peer"
 [[ "$(shasum -a256 "$scratch/run/peer" | cut -d' ' -f1)" == "$WANG_GATE_PEER_SHA256" ]] || exit 2
fi
shasum -a256 "$scratch/run/peer"
cd "$scratch/run"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 -sha256 -subj '/CN=Ephemeral Redis Gate CA' -addext 'basicConstraints=critical,CA:TRUE' -addext 'keyUsage=critical,keyCertSign,cRLSign' -keyout ca.key -out ca.pem >/dev/null 2>&1
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -subj '/CN=localhost' -keyout server.key -out server.csr >/dev/null 2>&1
printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=serverAuth\nsubjectAltName=DNS:localhost,IP:127.0.0.1\n' > server.ext
openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -set_serial 1 -days 1 -sha256 -extfile server.ext -out server.pem >/dev/null 2>&1
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 -sha256 -subj '/CN=Ephemeral Wrong CA' -addext 'basicConstraints=critical,CA:TRUE' -addext 'keyUsage=critical,keyCertSign,cRLSign' -keyout wrong.key -out wrong.pem >/dev/null 2>&1
openssl x509 -in ca.pem -outform DER -out ca.der
openssl x509 -in wrong.pem -outform DER -out wrong.der
rm ca.key wrong.key wrong.pem server.csr server.ext
[[ -z "$(docker --context kiri ps -q)" ]];sleep 2;[[ -z "$(docker --context kiri ps -q)" ]]
[[ "$(docker --context kiri image inspect redis:7-alpine --format '{{.Architecture}} {{.Id}}')" == "arm64 sha256:eab78b9649d5ca8b91192621c91136c9c1465a81338fb686fbc02bac4dd851ae" ]]
[[ "$(docker --context kiri image inspect ubuntu:24.04 --format '{{.Architecture}} {{.Id}}')" == "amd64 sha256:6226d003cc97b3276d3822186efd8a17356b0c186e7210dd1fd8fc71d2ec1969" ]]
cat > users.acl <<'ACL'
user default off
user fixture on >synthetic-fixture-secret ~fixture:* &fixture:* +ping +get +set +incr +multi +exec +xadd +xgroup|create +xreadgroup +xack +xautoclaim +xpending +xlen +publish
ACL
cat > redis.conf <<'CONF'
bind 127.0.0.1
port 0
tls-port 16379
tls-cert-file /bench/server.pem
tls-key-file /bench/server.key
tls-ca-cert-file /bench/ca.pem
tls-auth-clients no
tls-protocols "TLSv1.3"
protected-mode yes
save ""
appendonly no
maxmemory 16mb
maxmemory-policy noeviction
dir /data
aclfile /bench/users.acl
CONF
# Only disposable fixture data is made readable by the unprivileged guest.
chmod 755 "$scratch/run" "$scratch/run/client" "$scratch/run/client/wang-redis-tls-gate" "$scratch/run/peer"
chmod 644 server.key server.pem ca.pem ca.der wrong.der users.acl redis.conf
server_name="wang-redis-tls-$(basename "$scratch")"
server_id=$(docker --context kiri run -d --rm --name "$server_name" --pull=never --platform linux/arm64 --network none --memory 128m --cpus 0.5 --pids-limit 64 --user 65534:65534 --cap-drop ALL --security-opt no-new-privileges --tmpfs /data:rw,size=8m,mode=0700,uid=65534,gid=65534 --mount type=bind,src="$scratch/run",dst=/bench,readonly redis:7-alpine redis-server /bench/redis.conf)
cli(){ docker --context kiri exec -e REDISCLI_AUTH=synthetic-fixture-secret "$server_id" redis-cli --no-auth-warning --tls --cacert /bench/ca.pem --user fixture -h 127.0.0.1 -p 16379 "$@"; }
ready=0
for _ in $(seq 1 40); do
 if [[ "$(cli PING 2>/dev/null || true)" == PONG ]]; then ready=1;break;fi
 sleep 0.1
done
if [[ "$ready" != 1 ]]; then docker --context kiri logs --tail=20 "$server_id" >&2 || true;echo "disposable TLS-only Redis failed startup" >&2;exit 1;fi
docker --context kiri exec "$server_id" redis-server --version
# Server is private namespace, no host port. Client and independent peer share
# only this dedicated loopback; no user DB or Docker image pulls.
docker --context kiri run --rm --pull=never --platform linux/amd64 --network "container:$server_id" --memory 256m --cpus 1 --pids-limit 128 --mount type=bind,src="$scratch/run",dst=/bench,readonly --workdir /bench ubuntu:24.04 timeout -k 3s 25s sh -c 'env -i CWANG=0 PATH= /bench/client/wang-redis-tls-gate actual 127.0.0.1:16379 ca.der && /bench/peer /bench/client/wang-redis-tls-gate'
[[ "$(cli GET fixture:counter)" == 2 ]]
[[ "$(cli GET fixture:text)" == 中 ]]
# Exact derived Streams key, independent CLI confirms one record and zero PEL.
key="fixture:stock:stream:$(printf '13:fixture:stockevents' | shasum -a256 | cut -d' ' -f1)"
[[ "$(cli XLEN "$key")" == 1 ]]
[[ "$(cli --raw XPENDING "$key" workers | head -1)" == 0 ]]
echo "Actual disposable TLS-only Redis independent counter/text/one stream/zero PEL exact"
