#!/usr/bin/env bats
# CLI behaviour that needs neither QEMU nor a Mac, unless a test says otherwise. Each test gets its
# own empty QVM_HOME.

setup() {
  export QVM_HOME="$BATS_TEST_TMPDIR/vm"
  QVM="$BATS_TEST_DIRNAME/../qvm"
}

on_apple_silicon_with_qemu() {
  [[ $(uname -sm) == "Darwin arm64" ]] && command -v qemu-img >/dev/null
}

@test "help lists every command" {
  run "$QVM" --help
  [ "$status" -eq 0 ]
  for cmd in new cli gui stop rm ls pull prune --version; do
    [[ $output == *"qvm $cmd"* ]] || false
  done
}

@test "--version prints the version" {
  run "$QVM" --version
  [ "$status" -eq 0 ]
  [[ $output =~ ^qvm\ [0-9]+\.[0-9]+\.[0-9]+$ ]] || false
}

@test "an unknown command prints the usage and fails" {
  run "$QVM" frobnicate
  [ "$status" -eq 1 ]
  [[ $output == *"Usage:"* ]] || false
}

@test "ls without any VMs prints only the header" {
  run "$QVM" ls
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [[ ${lines[0]} == NAME* ]] || false
}

@test "new rejects invalid names" {
  long=$(printf 'a%.0s' {1..32})
  for bad in "" Upper "has space" ../escape a_b "$long"; do
    run "$QVM" new "$bad"
    [ "$status" -eq 1 ]
    [[ $output == *"invalid VM name"* ]] || false
  done
}

@test "new rejects bad option values before creating anything" {
  run "$QVM" new box --cpus
  [ "$status" -eq 1 ]
  [[ $output == *"--cpus needs a value"* ]] || false
  run "$QVM" new box --cpus 0
  [ "$status" -eq 1 ]
  [[ $output == *"--cpus wants a number"* ]] || false
  run "$QVM" new box --mem 4
  [ "$status" -eq 1 ]
  [[ $output == *"--mem wants a size"* ]] || false
  run "$QVM" new box --disk 20M
  [ "$status" -eq 1 ]
  [[ $output == *"--disk wants a size"* ]] || false
  run "$QVM" new box --disk 3G # smaller than the Debian image
  [ "$status" -eq 1 ]
  [[ $output == *"at least 4G"* ]] || false
  run "$QVM" new box --keymap 'no;rm'
  [ "$status" -eq 1 ]
  [[ $output == *"--keymap wants an XKB layout"* ]] || false
  run "$QVM" new box --bogus
  [ "$status" -eq 1 ]
  [[ $output == *"unknown option: --bogus"* ]] || false
  [ ! -e "$QVM_HOME" ]
}

@test "new refuses a QVM_HOME with a comma before creating anything" {
  run env QVM_HOME="$BATS_TEST_TMPDIR/a,b" "$QVM" new box
  [ "$status" -eq 1 ]
  [[ $output == *"must not contain a comma"* ]] || false
  [ ! -e "$BATS_TEST_TMPDIR/a,b" ]
}

@test "commands that need a VM fail cleanly when it does not exist" {
  for cmd in cli gui stop rm; do
    run "$QVM" "$cmd" ghost </dev/null
    [ "$status" -eq 1 ]
    [[ $output == *"no VM named 'ghost'"* ]] || false
  done
  run "$QVM" cli --offline ghost
  [ "$status" -eq 1 ]
  [[ $output == *"no VM named 'ghost'"* ]] || false
}

@test "cli, gui, rm and prune reject unknown options" {
  run "$QVM" cli --fullscreen ghost
  [ "$status" -eq 1 ]
  [[ $output == *"unknown option: --fullscreen"* ]] || false
  run "$QVM" gui ghost --fullscreen
  [ "$status" -eq 1 ]
  [[ $output == *"unknown option: --fullscreen"* ]] || false
  run "$QVM" rm ghost --force
  [ "$status" -eq 1 ]
  [[ $output == *"unknown option: --force"* ]] || false
  run "$QVM" prune --all
  [ "$status" -eq 1 ]
  [[ $output == *"unknown option: --all"* ]] || false
}

@test "rm refuses a name that points outside QVM_HOME" {
  mkdir -p "$BATS_TEST_TMPDIR/outside"
  run "$QVM" rm --yes ../outside
  [ "$status" -eq 1 ]
  [ -d "$BATS_TEST_TMPDIR/outside" ]
}

@test "rm deletes nothing without --yes when stdin is not a terminal" {
  mkdir -p "$QVM_HOME/half"
  run "$QVM" rm half </dev/null
  [ "$status" -eq 1 ]
  [[ $output == *"without --yes"* ]] || false
  [ -d "$QVM_HOME/half" ]
}

@test "ls shows a stopped VM and ignores a stale pid file" {
  mkdir -p "$QVM_HOME/box"
  : >"$QVM_HOME/box/disk.qcow2"
  echo cli >"$QVM_HOME/box/kind"
  echo 2201 >"$QVM_HOME/box/port"
  echo headless >"$QVM_HOME/box/mode"
  echo $$ >"$QVM_HOME/box/qemu.pid" # a live process, but not QEMU
  run "$QVM" ls
  [ "$status" -eq 0 ]
  [[ ${lines[1]} =~ ^box\ +cli\ +stopped\ +2201 ]] || false
}

@test "ls shows a half-created VM and rm --yes removes it" {
  mkdir -p "$QVM_HOME/half"
  run "$QVM" ls
  [ "$status" -eq 0 ]
  [[ ${lines[1]} =~ ^half\ +-\ +incomplete ]] || false
  run "$QVM" rm --yes half
  [ "$status" -eq 0 ]
  [ ! -e "$QVM_HOME/half" ]
}

@test "prune without any images says so" {
  run "$QVM" prune
  [ "$status" -eq 0 ]
  [[ $output == *"No Debian images yet"* ]] || false
}

@test "prune deletes only images that are neither current nor the base of a VM" {
  if ! on_apple_silicon_with_qemu; then skip "needs qemu-img on an Apple Silicon Mac"; fi
  base="$QVM_HOME/.base"
  mkdir -p "$base" "$QVM_HOME/box"
  for h in aaaaaaaaaaaa bbbbbbbbbbbb cccccccccccc; do
    qemu-img create -q -f qcow2 "$base/debian-13-$h.qcow2" 1M
  done
  ln -s debian-13-bbbbbbbbbbbb.qcow2 "$base/current.qcow2"
  qemu-img create -q -f qcow2 -F qcow2 -b "$base/debian-13-aaaaaaaaaaaa.qcow2" "$QVM_HOME/box/disk.qcow2"
  run "$QVM" prune </dev/null
  [ "$status" -eq 1 ]
  [ -e "$base/debian-13-cccccccccccc.qcow2" ]
  run "$QVM" prune --yes
  [ "$status" -eq 0 ]
  [ -e "$base/debian-13-aaaaaaaaaaaa.qcow2" ]
  [ -e "$base/debian-13-bbbbbbbbbbbb.qcow2" ]
  [ ! -e "$base/debian-13-cccccccccccc.qcow2" ]
}

@test "prune deletes nothing when it cannot tell which image a VM is based on" {
  if ! on_apple_silicon_with_qemu; then skip "needs qemu-img on an Apple Silicon Mac"; fi
  # qemu-img escapes the backslash in its JSON output, so the base's path does not resolve.
  home="$BATS_TEST_TMPDIR/back\\slash"
  base="$home/.base"
  mkdir -p "$base" "$home/box"
  for h in aaaaaaaaaaaa bbbbbbbbbbbb; do
    qemu-img create -q -f qcow2 "$base/debian-13-$h.qcow2" 1M
  done
  ln -s debian-13-bbbbbbbbbbbb.qcow2 "$base/current.qcow2"
  qemu-img create -q -f qcow2 -F qcow2 -b "$base/debian-13-aaaaaaaaaaaa.qcow2" "$home/box/disk.qcow2"
  run env QVM_HOME="$home" "$QVM" prune --yes
  [ "$status" -eq 1 ]
  [[ $output == *"nothing was deleted"* ]] || false
  [ -e "$base/debian-13-aaaaaaaaaaaa.qcow2" ]
}

@test "new stops before touching QVM_HOME on a host that is not an Apple Silicon Mac" {
  if [[ $(uname -sm) == "Darwin arm64" ]]; then skip "this would create a real VM"; fi
  run "$QVM" new box
  [ "$status" -eq 1 ]
  [[ $output == *"needs macOS on Apple Silicon"* ]] || false
  [ ! -e "$QVM_HOME" ]
}
