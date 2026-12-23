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

# A curl that serves a fixed image and SHA512SUMS; ARGV is logged so tests can see what was fetched.
fake_curl() { # SUMS_HASH
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat >"$BATS_TEST_TMPDIR/bin/curl" <<EOS
#!/bin/bash
out=""
url=""
while (( \$# )); do
  case \$1 in
    -o) out=\$2; shift ;;
    https://*) url=\$1 ;;
  esac
  shift
done
case \$url in
  */SHA512SUMS) printf '%s  debian-13-generic-arm64.qcow2\n' "$1" ;;
  *) printf 'image bytes' >"\$out" ;;
esac
EOS
  chmod +x "$BATS_TEST_TMPDIR/bin/curl"
}

@test "pull keeps an image that matches SHA512SUMS and points current at it" {
  sum=$(printf 'image bytes' | shasum -a 512 | awk '{print $1}')
  fake_curl "$sum"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" "$QVM" pull
  [ "$status" -eq 0 ]
  [ -f "$QVM_HOME/.base/debian-13-${sum:0:12}.qcow2" ]
  [ "$(readlink "$QVM_HOME/.base/current.qcow2")" = "debian-13-${sum:0:12}.qcow2" ]
  [ ! -e "$QVM_HOME/.base/download.part" ]
  [ ! -e "$QVM_HOME/.lock" ]
}

@test "pull rejects an image that does not match SHA512SUMS and leaves nothing behind" {
  fake_curl "$(printf '0%.0s' {1..128})"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" "$QVM" pull
  [ "$status" -eq 1 ]
  [[ $output == *"does not match"* ]] || false
  [ -z "$(ls -A "$QVM_HOME/.base")" ]
  [ ! -e "$QVM_HOME/.lock" ]
}

@test "pull clears a stale lock left by a dead qvm" {
  mkdir -p "$QVM_HOME/.lock"
  echo 999999 >"$QVM_HOME/.lock/pid" # no such process: a stale lock is cleared
  sum=$(printf 'image bytes' | shasum -a 512 | awk '{print $1}')
  fake_curl "$sum"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" "$QVM" pull
  [ "$status" -eq 0 ]
  [ ! -e "$QVM_HOME/.lock" ]
}

@test "ls does not take another VM's QEMU with a recycled pid for this VM" {
  mkdir -p "$QVM_HOME/box" "$QVM_HOME/other"
  for v in box other; do
    : >"$QVM_HOME/$v/disk.qcow2"
    echo cli >"$QVM_HOME/$v/kind"
    echo 2201 >"$QVM_HOME/$v/port"
    echo headless >"$QVM_HOME/$v/mode"
  done
  (exec -a "qemu-system-aarch64 -name other -machine virt" sleep 30) &
  qpid=$!
  echo "$qpid" >"$QVM_HOME/box/qemu.pid"
  echo "$qpid" >"$QVM_HOME/other/qemu.pid"
  sleep 0.3
  run "$QVM" ls
  kill "$qpid"
  [ "$status" -eq 0 ]
  [[ $output == *"box "*stopped* ]] || false
  [[ $output == *"other "*running* ]] || false
}

@test "ls copes with a VM directory that lacks its metadata files" {
  mkdir -p "$QVM_HOME/box"
  : >"$QVM_HOME/box/disk.qcow2"
  run "$QVM" ls
  [ "$status" -eq 0 ]
  [[ ${lines[1]} =~ ^box\ +-\ +stopped ]] || false
}

@test "UEFI firmware is found under both QEMU's old and new vars file name" {
  if ! [[ $(uname -sm) == "Darwin arm64" ]]; then skip "needs the Apple Silicon check to pass"; fi
  for vars in edk2-arm-vars.fd edk2-aarch64-vars.fd; do
    rm -rf "$BATS_TEST_TMPDIR/fw"
    mkdir -p "$BATS_TEST_TMPDIR/fw/bin" "$BATS_TEST_TMPDIR/fw/share/qemu" "$QVM_HOME/.base"
    printf '#!/bin/sh\nexit 0\n' >"$BATS_TEST_TMPDIR/fw/bin/qemu-system-aarch64"
    cp "$BATS_TEST_TMPDIR/fw/bin/qemu-system-aarch64" "$BATS_TEST_TMPDIR/fw/bin/qemu-img"
    chmod +x "$BATS_TEST_TMPDIR/fw/bin/"*
    : >"$BATS_TEST_TMPDIR/fw/share/qemu/edk2-aarch64-code.fd"
    : >"$BATS_TEST_TMPDIR/fw/share/qemu/$vars"
    run env PATH="$BATS_TEST_TMPDIR/fw/bin:/usr/bin:/bin" "$QVM" prune --yes
    [ "$status" -eq 0 ]
    [[ $output == *"Nothing to prune"* ]] || false
  done
  rm "$BATS_TEST_TMPDIR/fw/share/qemu/$vars"
  run env PATH="$BATS_TEST_TMPDIR/fw/bin:/usr/bin:/bin" "$QVM" prune --yes
  [ "$status" -eq 1 ]
  [[ $output == *"UEFI firmware is missing"* ]] || false
}

@test "rm stops a QEMU that ignores its monitor before deleting the VM" {
  mkdir -p "$QVM_HOME/box"
  : >"$QVM_HOME/box/disk.qcow2"
  (exec -a "qemu-system-aarch64 -name box -machine virt" sleep 60) &
  qpid=$!
  echo "$qpid" >"$QVM_HOME/box/qemu.pid"
  sleep 0.3
  run "$QVM" rm --yes box
  kill "$qpid" 2>/dev/null || true
  [ "$status" -eq 0 ]
  [ ! -e "$QVM_HOME/box" ]
  run kill -0 "$qpid"
  [ "$status" -ne 0 ]
}
