# tunnel-registry

A small registry-driven manager for named SSH tunnels. Each entry in `tunnels.yml` describes one local forward; `bin/tunnel` starts, stops, and inspects those forwards without editing shell aliases.

## Quick start

```sh
git clone https://github.com/asanowrasim/tunnel-registry.git
cd tunnel-registry
./bin/tunnel list
```

The list command prints the registry and the current process state:

```text
NAME         STATE    FORWARD                         HOST
db           stopped  127.0.0.1:15432 -> 127.0.0.1:5432 bastion.internal
redis        stopped  127.0.0.1:16379 -> 127.0.0.1:6379 bastion.internal
metrics      running  127.0.0.1:19090 -> 127.0.0.1:9090 ops.internal
```

Start one tunnel and check it:

```sh
./bin/tunnel start db
./bin/tunnel status db
```

```text
started db (pid 48213)
db is running (pid 48213)
```

Stop it with `./bin/tunnel stop db`.

## Registry model

The registry is a narrow YAML subset: one `tunnels:` list, one mapping per tunnel, and scalar values only. The parser reads `name`, `host`, `user`, `local_port`, `remote_host`, and `remote_port`; comments and blank lines are ignored. Unknown keys are not interpreted, which keeps the format stable for hand editing.

Ports are validated as integers in `1..65535`. Names are restricted to letters, digits, underscores, and hyphens. Host and user fields are restricted to conservative token characters so they cannot inject extra `ssh` arguments.

## Commands

| Command | Behavior |
| --- | --- |
| `list` | Print registry entries with runtime state |
| `start NAME` | Launch `ssh -N -L ...` in the background |
| `stop NAME` | Terminate the stored PID and remove the pid file |
| `restart NAME` | Stop then start the named tunnel |
| `status NAME` | Report running state and PID |

Runtime files live under `${TUNNEL_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/tunnel-manager}`. Logs are appended to `NAME.log`; pid files are `NAME.pid`. Override `TUNNEL_CONFIG` to point at a different registry.

## Development and tests

The implementation is Bash with no external dependencies. The test harness injects a fake `ssh` into `PATH`, so lifecycle tests do not open network connections.

```sh
./tests/run_tests.sh
```

Expected output:

```text
ok - parser reads two entries
ok - lookup returns db entry
ok - valid entry accepted
ok - invalid port rejected
ok - unknown tunnel fails
ok - start writes a live pid file
ok - stop removes the pid file
```

## Limits and license

This tool manages local forwards only. It does not supervise reconnects, rotate credentials, or replace a service manager. Use `ssh` configuration for host aliases and authentication. Released under the MIT license; see `LICENSE`.
