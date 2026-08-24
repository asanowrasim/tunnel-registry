#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../lib/tunnel.sh
. "$ROOT_DIR/lib/tunnel.sh"

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

pass() { printf 'ok - %s\n' "$1"; }
fail() { printf 'not ok - %s\n' "$1" >&2; exit 1; }

cat > "$TMP_DIR/tunnels.yml" <<'EOF'
tunnels:
  - name: db
    host: bastion.internal
    user: deploy
    local_port: 15432
    remote_host: 127.0.0.1
    remote_port: 5432
  - name: cache
    host: bastion.internal
    user: deploy
    local_port: 16379
    remote_host: 127.0.0.1
    remote_port: 6379
EOF

count=$(parse_registry "$TMP_DIR/tunnels.yml" | wc -l | tr -d ' ')
[ "$count" -eq 2 ] || fail "parser reads two entries"
pass "parser reads two entries"

entry=$(lookup_tunnel db "$TMP_DIR/tunnels.yml")
case $entry in
  db*) ;;
  *) fail "lookup returns db entry" ;;
esac
pass "lookup returns db entry"

if validate_entry db bastion.internal deploy 15432 127.0.0.1 5432; then
  pass "valid entry accepted"
else
  fail "valid entry accepted"
fi

if validate_entry db bastion.internal deploy 0 127.0.0.1 5432; then
  fail "invalid port rejected"
fi
pass "invalid port rejected"

mkdir -p "$TMP_DIR/bin"
cat > "$TMP_DIR/bin/ssh" <<'EOF'
#!/usr/bin/env bash
while [ "$#" -gt 0 ]; do
  case "$1" in
    -L|-o) shift 2 ;;
    *) shift ;;
  esac
done
exec sleep 5
EOF
chmod +x "$TMP_DIR/bin/ssh"
export PATH="$TMP_DIR/bin:$PATH"
export TUNNEL_STATE_DIR="$TMP_DIR/state"

if start_tunnel missing "$TMP_DIR/tunnels.yml" >/dev/null 2>&1; then
  fail "unknown tunnel fails"
fi
pass "unknown tunnel fails"

start_tunnel db "$TMP_DIR/tunnels.yml" >/dev/null
is_running db || fail "start writes a live pid file"
pass "start writes a live pid file"

stop_tunnel db >/dev/null
if is_running db; then
  fail "stop removes the pid file"
fi
pass "stop removes the pid file"

printf 'all tests passed\n'
