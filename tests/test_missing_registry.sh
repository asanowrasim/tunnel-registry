#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=../lib/tunnel.sh
. "$ROOT_DIR/lib/tunnel.sh"

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

if list_tunnels "$TMP_DIR/missing.yml" >/dev/null 2>&1; then
  printf 'missing registry should fail\n' >&2
  exit 1
fi

printf 'ok - missing registry fails cleanly\n'
