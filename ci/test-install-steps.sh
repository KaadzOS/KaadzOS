#!/bin/sh
# Check the installer step timer, its markers in the install scripts and the
# live Calamares log relay in the CI driver. No Calamares or chroot is needed.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-install-step"
cleanup="$root/config/includes.chroot/usr/local/bin/kaadzos-install-live-cleanup"
finalize="$root/config/includes.chroot/usr/local/bin/kaadzos-install-finalize"
driver="$root/config/includes.chroot/usr/local/bin/kaadzos-ci-install"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

for script in "$helper" "$cleanup" "$finalize" "$driver"; do
  [ -x "$script" ] || fail "$script is not executable"
  dash -n "$script" || fail "$script does not parse as POSIX sh"
done

# A begin/end pair writes both markers, and the end marker carries the
# elapsed seconds. The state and serial paths are overridden for the test;
# the serial file stands in for an existing device node.
: > "$tmp/serial"
KAADZOS_STEP_STATE="$tmp/state" KAADZOS_STEP_SERIAL="$tmp/serial" \
  "$helper" begin demo >/dev/null
sleep 1
KAADZOS_STEP_STATE="$tmp/state" KAADZOS_STEP_SERIAL="$tmp/serial" \
  "$helper" end demo >/dev/null

grep -qx 'KAADZOS_INSTALL_STEP begin name=demo since=0s' "$tmp/serial" \
  || fail "the begin marker is missing from the serial output"
grep -Eq '^KAADZOS_INSTALL_STEP end name=demo elapsed=[1-9][0-9]*s since=[1-9][0-9]*s$' \
  "$tmp/serial" \
  || fail "the end marker has no elapsed time"

# A bare mark keeps the caller's text.
KAADZOS_STEP_STATE="$tmp/state" KAADZOS_STEP_SERIAL="$tmp/serial" \
  "$helper" mark "target ready" >/dev/null
grep -qx 'KAADZOS_INSTALL_STEP mark target ready' "$tmp/serial" \
  || fail "the mark marker is missing"

# An invalid step name must be refused, and a disabled serial must not write.
if KAADZOS_STEP_STATE="$tmp/state" KAADZOS_STEP_SERIAL=none \
  "$helper" begin 'bad name' >/dev/null 2>&1; then
  fail "an invalid step name was accepted"
fi
if [ -e "$tmp/extra" ]; then
  fail "the serial override wrote to an unexpected path"
fi

# Every step in the two chroot scripts has a begin and an end marker.
for pair in cleanup cleanup.detect cleanup.purge cleanup.files cleanup.initramfs; do
  grep -Eq "^[[:space:]]*step begin $pair\$" "$cleanup" \
    || fail "kaadzos-install-live-cleanup is missing 'step begin $pair'"
  grep -Eq "^[[:space:]]*step end $pair\$" "$cleanup" \
    || fail "kaadzos-install-live-cleanup is missing 'step end $pair'"
done
for pair in finalize finalize.live-files finalize.greeter finalize.units \
            finalize.apt-sources finalize.installed; do
  grep -Eq "^[[:space:]]*step begin $pair\$" "$finalize" \
    || fail "kaadzos-install-finalize is missing 'step begin $pair'"
  grep -Eq "^[[:space:]]*step end $pair\$" "$finalize" \
    || fail "kaadzos-install-finalize is missing 'step end $pair'"
done

# The timer must not stay in the installed system.
grep -q 'rm -f /usr/local/bin/kaadzos-install-step' "$finalize" \
  || fail "kaadzos-install-finalize must remove the timer helper"

# The CI driver asks for verbose logs and relays them live, ending when
# Calamares exits.
grep -q -- '-D8' "$driver" || fail "the CI driver must raise the Calamares log level"
grep -q 'tail -n +1 -f --pid="\$cal_pid"' "$driver" \
  || fail "the CI driver must relay the Calamares log to the serial console"
grep -q 'stop_relay' "$driver" || fail "the CI driver must stop the log relay"

[ "$failed" -eq 0 ] || exit 1
echo "installer step timing is valid"
