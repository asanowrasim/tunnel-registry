# Registry notes

The manager treats `tunnels.yml` as an interface, not as a general YAML document. This note records the assumptions behind that choice and the failure modes the parser accepts.

## Subset

- A top-level `tunnels:` key opens the list.
- Each list item begins with `- name: <token>`.
- Supported keys are `host`, `user`, `local_port`, `remote_host`, and `remote_port`.
- Values are unquoted scalars; comments begin with `#` on their own line.
- Blank lines and comments are ignored.

The parser is line-oriented because the repository is intended to run from a dotfiles checkout with no package installation step. A full YAML parser would add a dependency without improving the registry's hand-edited use case.

## Validation boundary

The shell layer validates names, ports, and token characters before constructing an `ssh` command. The registry is still trusted input: it is expected to come from the same user account that runs the manager.

## Runtime state

PID files and logs are separated from the registry. This keeps a dirty runtime directory from changing the declarative configuration and makes `git status` quiet during normal use.

## Known limits

Nested mappings, quoted values, multi-document files, and anchors are outside the subset. A registry that uses them should be converted to the supported shape before use.
