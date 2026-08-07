# shellcheck shell=bash

parse_registry() {
  local file=$1
  awk '
    function trim(value) {
      gsub(/^[ \t]+|[ \t]+$/, "", value)
      return value
    }
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*$/ { next }
    /^[[:space:]]*tunnels:[[:space:]]*$/ { in_tunnels = 1; next }
    in_tunnels && /^[[:space:]]*-[[:space:]]*name:[[:space:]]*/ {
      if (name != "") {
        print name "\t" host "\t" user "\t" local_port "\t" remote_host "\t" remote_port
      }
      name = trim($0)
      sub(/^[[:space:]]*-[[:space:]]*name:[[:space:]]*/, "", name)
      host = ""
      user = ""
      local_port = ""
      remote_host = ""
      remote_port = ""
      next
    }
    in_tunnels && /^[[:space:]]+[a-z_]+:/ {
      key = trim($0)
      sub(/:.*/, "", key)
      value = trim($0)
      sub(/^[^:]*:[[:space:]]*/, "", value)
      if (key == "host") host = value
      else if (key == "user") user = value
      else if (key == "local_port") local_port = value
      else if (key == "remote_host") remote_host = value
      else if (key == "remote_port") remote_port = value
    }
    END {
      if (name != "") {
        print name "\t" host "\t" user "\t" local_port "\t" remote_host "\t" remote_port
      }
    }
  ' "$file"
}

validate_token() {
  local value=$1
  case $value in
    ''|*[!A-Za-z0-9._-]*) return 1 ;;
  esac
  return 0
}

validate_port() {
  local value=$1
  case $value in
    ''|*[!0-9]*) return 1 ;;
  esac
  [ "$value" -ge 1 ] && [ "$value" -le 65535 ]
}

validate_entry() {
  local name=$1 host=$2 user=$3 local_port=$4 remote_host=$5 remote_port=$6
  validate_token "$name" || return 1
  validate_token "$host" || return 1
  validate_token "$user" || return 1
  validate_token "$remote_host" || return 1
  validate_port "$local_port" || return 1
  validate_port "$remote_port" || return 1
}

state_root() {
  if [ -n "${TUNNEL_STATE_DIR:-}" ]; then
    printf '%s\n' "$TUNNEL_STATE_DIR"
  elif [ -n "${XDG_STATE_HOME:-}" ]; then
    printf '%s/tunnel-manager\n' "$XDG_STATE_HOME"
  else
    printf '%s/.local/state/tunnel-manager\n' "$HOME"
  fi
}

ensure_state() {
  mkdir -p "$(state_root)"
}

pid_path() {
  printf '%s/%s.pid\n' "$(state_root)" "$1"
}

log_path() {
  printf '%s/%s.log\n' "$(state_root)" "$1"
}

lookup_tunnel() {
  local wanted=$1 file=$2 name host user local_port remote_host remote_port
  if [ ! -f "$file" ]; then
    printf 'registry not found: %s\n' "$file" >&2
    return 1
  fi
  while IFS=$'\t' read -r name host user local_port remote_host remote_port; do
    if [ "$name" = "$wanted" ]; then
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$host" "$user" "$local_port" "$remote_host" "$remote_port"
      return 0
    fi
  done < <(parse_registry "$file")
  return 1
}

is_running() {
  local name=$1 pidfile pid
  pidfile=$(pid_path "$name")
  [ -f "$pidfile" ] || return 1
  pid=$(cat "$pidfile" 2>/dev/null || true)
  case $pid in
    ''|*[!0-9]*) return 1 ;;
  esac
  kill -0 "$pid" 2>/dev/null
}

start_tunnel() {
  local name=$1 config=$2 entry host user local_port remote_host remote_port pidfile logfile pid ignored
  if ! entry=$(lookup_tunnel "$name" "$config"); then
    printf 'unknown tunnel: %s\n' "$name" >&2
    return 1
  fi
  IFS=$'\t' read -r ignored host user local_port remote_host remote_port <<< "$entry"
  if ! validate_entry "$name" "$host" "$user" "$local_port" "$remote_host" "$remote_port"; then
    printf 'invalid registry entry: %s\n' "$name" >&2
    return 1
  fi
  if is_running "$name"; then
    printf '%s is already running\n' "$name"
    return 0
  fi
  ensure_state
  pidfile=$(pid_path "$name")
  logfile=$(log_path "$name")
  rm -f "$pidfile"
  ssh -N -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 \
    -L "${local_port}:${remote_host}:${remote_port}" "${user}@${host}" \
    >>"$logfile" 2>&1 &
  pid=$!
  printf '%s\n' "$pid" > "$pidfile"
  sleep 0.2
  if ! kill -0 "$pid" 2>/dev/null; then
    rm -f "$pidfile"
    printf 'failed to start %s; see %s\n' "$name" "$logfile" >&2
    return 1
  fi
  printf 'started %s (pid %s)\n' "$name" "$pid"
}

stop_tunnel() {
  local name=$1 pidfile pid attempt
  pidfile=$(pid_path "$name")
  if ! is_running "$name"; then
    rm -f "$pidfile"
    printf '%s is not running\n' "$name"
    return 0
  fi
  pid=$(cat "$pidfile" 2>/dev/null || true)
  kill "$pid" 2>/dev/null || true
  attempt=0
  while kill -0 "$pid" 2>/dev/null && [ "$attempt" -lt 20 ]; do
    sleep 0.1
    attempt=$((attempt + 1))
  done
  if kill -0 "$pid" 2>/dev/null; then
    kill -9 "$pid" 2>/dev/null || true
  fi
  rm -f "$pidfile"
  printf 'stopped %s\n' "$name"
}

list_tunnels() {
  local config=$1 name host user local_port remote_host remote_port state
  if [ ! -f "$config" ]; then
    printf 'registry not found: %s\n' "$config" >&2
    return 1
  fi
  printf '%-12s %-8s %-31s %s\n' "NAME" "STATE" "FORWARD" "HOST"
  while IFS=$'\t' read -r name host user local_port remote_host remote_port; do
    if is_running "$name"; then
      state="running"
    else
      state="stopped"
    fi
    printf '%-12s %-8s %-31s %s\n' "$name" "$state" "${local_port}:${remote_host}:${remote_port}" "$host"
  done < <(parse_registry "$config")
}

status_tunnel() {
  local name=$1 pidfile pid
  pidfile=$(pid_path "$name")
  if is_running "$name"; then
    pid=$(cat "$pidfile" 2>/dev/null || true)
    printf '%s is running (pid %s)\n' "$name" "$pid"
    return 0
  fi
  printf '%s is not running\n' "$name"
  return 1
}

restart_tunnel() {
  local name=$1 config=$2
  stop_tunnel "$name"
  start_tunnel "$name" "$config"
}
