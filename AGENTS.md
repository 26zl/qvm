# Instructions for coding agents

qvm is a single Bash script that creates and runs Debian 13 VMs in QEMU on Apple Silicon Macs. It
runs as the user, starts processes in the background and deletes directories, so work
conservatively.

## Commands

- `make lint`: shellcheck, `shfmt -i 2 -ci -d` and `zsh -n` on the completion.
- `make test`: the bats suite in `tests/qvm.bats`. It needs neither QEMU nor a Mac and uses a
  temporary `QVM_HOME`.
- `make smoke`: creates, uses, stops and deletes a real VM. Needs macOS on Apple Silicon, QEMU and
  network access, and takes about a minute.

## Boundaries

- The script must run on macOS's `/bin/bash` 3.2: no `mapfile`, associative arrays, `${var,,}` or
  namerefs.
- Never touch the user's own VMs: the bats suite uses a temporary `QVM_HOME`, and the smoke test
  deletes only the `smoke-*` VM it created.
- Never print or log a VM password, and never commit anything from `QVM_HOME`.
- Keep the security defaults: no shared folders; ssh bound to 127.0.0.1 with qvm's own key,
  `-F /dev/null` and no agent; user-mode networking; the seed ISO deleted after the first boot.
- Validate every value that reaches QEMU options, cloud-init YAML or a path before using it.
- Never change the PCI addresses or the disk's `bootindex` in `start_vm`: existing VMs store the
  disk's path in their UEFI variables, and `make smoke` checks that a second boot skips network
  boot.
- `rm` and `prune` ask before deleting; tests pass `--yes` or give them stdin from `/dev/null`,
  since a prompt would otherwise wait on the terminal.
- The version lives only in `VERSION` at the top of `qvm`; a release is a tag `vX.Y.Z` on `main`.
- A new command or option updates `usage`, `README.md`, `completions/_qvm` and the tests.
- Keep comments to non-obvious intent. Do not commit or push unless asked.
