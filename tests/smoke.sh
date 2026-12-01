#!/bin/bash
# End-to-end check on a Mac: creates a VM, runs commands in it, boots it again normally and offline,
# and deletes it. Uses the real QVM_HOME so the Debian image is reused; the VM gets a unique smoke-*
# name.
set -euo pipefail

qvm=$(cd "$(dirname "$0")/.." && pwd)/qvm
name=smoke-$(date +%s)
home=${QVM_HOME:-$HOME/vm}
listener=""

fail() {
  printf 'smoke: %s\n' "$*" >&2
  exit 1
}
stop_listener() {
  if [[ -n $listener ]]; then
    kill "$listener" 2>/dev/null || true
    wait "$listener" 2>/dev/null || true
    listener=""
  fi
}
cleanup() {
  stop_listener
  "$qvm" rm --yes "$name" >/dev/null 2>&1 || true
}
trap cleanup EXIT

"$qvm" new "$name"
[[ ! -e $home/$name/seed.iso ]] || fail "seed.iso was not deleted after the first boot"

# shellcheck disable=SC2016 # expanded inside the VM
out=$("$qvm" cli "$name" 'echo "$(hostname) $(uname -m) $(cloud-init status)"; sudo -n true && echo sudo-ok')
[[ $out == *"$name aarch64 status: disabled"* ]] || fail "unexpected output: $out"
[[ $out == *sudo-ok* ]] || fail "sudo asks for a password"

listing=$("$qvm" ls)
grep -Eq "^$name +cli +running \(headless\)" <<<"$listing" || fail "ls does not show it running"
"$qvm" stop "$name"
listing=$("$qvm" ls)
grep -Eq "^$name +cli +stopped" <<<"$listing" || fail "ls does not show it stopped"

# The second boot runs without the seed ISO and must still boot from the disk, not the network.
"$qvm" cli "$name" true
if grep -q 'Start PXE' "$home/$name/console.log"; then fail "the second boot tried network boot"; fi
"$qvm" stop "$name"

# Offline, the VM reaches neither the internet nor a service on the Mac's loopback interface.
port=$((40000 + RANDOM % 20000))
nc -l 127.0.0.1 "$port" >/dev/null 2>&1 &
listener=$!
out=$("$qvm" cli --offline "$name" "timeout 5 bash -c 'exec 3<>/dev/tcp/10.0.2.2/$port' 2>/dev/null && echo mac-reached; timeout 8 curl -fsS -o /dev/null https://deb.debian.org 2>/dev/null && echo internet-reached; echo done") ||
  fail "could not reach the VM over ssh in offline mode"
stop_listener
[[ $out == "done" ]] || fail "offline mode let traffic through: $out"
listing=$("$qvm" ls)
grep -Eq "^$name +cli +running \(headless, offline\)" <<<"$listing" || fail "ls does not show it offline"
"$qvm" stop "$name"

echo "smoke test passed"
