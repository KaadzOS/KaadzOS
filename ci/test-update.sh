#!/bin/sh
# Functional checks for kaadzos-update without a real package manager.
# apt-get, apt-cache, dpkg-query, pkexec, sudo, pgrep and notify-send are fakes
# first in PATH, so nothing is installed and no polkit prompt is shown.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-update"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

[ -x "$helper" ] || fail "kaadzos-update is not executable"
dash -n "$helper" || fail "kaadzos-update does not parse as POSIX sh"

bin=$tmp/bin
log=$tmp/commands.log
mkdir -p "$bin"

export PATH="$bin:$PATH"
export KAADZOS_TEST_LOG="$log"
export XDG_CACHE_HOME="$tmp/cache"
export FAKE_VERSION_FILE="$tmp/installed"
export FAKE_CANDIDATE_FILE="$tmp/candidate"
export FAKE_UPGRADES_FILE="$tmp/upgrades"
state="$XDG_CACHE_HOME/kaadzos/update-state"

write_logger() {
  name=$1
  cat > "$bin/$name" <<EOF
#!/bin/sh
{
  printf '%s' '$name'
  for arg in "\$@"; do printf ' [%s]' "\$arg"; done
  printf '\\\\n'
} >> "\$KAADZOS_TEST_LOG"
EOF
  chmod +x "$bin/$name"
}

write_logger notify-send
write_logger apt-cache

cat > "$bin/pkexec" <<'EOF'
#!/bin/sh
{
  printf 'pkexec'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
exec "$@"
EOF
chmod +x "$bin/pkexec"

cat > "$bin/sudo" <<'EOF'
#!/bin/sh
while :; do
  case ${1:-} in
    -n|-E) shift ;;
    *) break ;;
  esac
done
if [ "${FAKE_SUDO_SILENT:-no}" = yes ]; then
  exec "$@"
fi
exit 1
EOF
chmod +x "$bin/sudo"

cat > "$bin/pgrep" <<'EOF'
#!/bin/sh
if [ "${FAKE_INSTALLER:-no}" = yes ]; then
  exit 0
fi
exit 1
EOF
chmod +x "$bin/pgrep"

cat > "$bin/dpkg-query" <<'EOF'
#!/bin/sh
if [ -s "$FAKE_VERSION_FILE" ]; then
  cat "$FAKE_VERSION_FILE"
  exit 0
fi
exit 1
EOF
chmod +x "$bin/dpkg-query"

cat > "$bin/apt-cache" <<'EOF'
#!/bin/sh
{
  printf 'apt-cache'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
installed=
[ -f "$FAKE_VERSION_FILE" ] && installed=$(cat "$FAKE_VERSION_FILE")
candidate=
[ -f "$FAKE_CANDIDATE_FILE" ] && candidate=$(cat "$FAKE_CANDIDATE_FILE")
printf 'kaadzos-desktop:\n  Installed: %s\n  Candidate: %s\n  Version table:\n' \
  "${installed:-none}" "${candidate:-none}"
EOF
chmod +x "$bin/apt-cache"

cat > "$bin/apt-get" <<'EOF'
#!/bin/sh
{
  printf 'apt-get'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
case ${FAKE_APT_MODE:-ok} in
  offline)
    echo 'E: Temporary failure resolving deb.debian.org' >&2
    exit 100
    ;;
  fail)
    echo 'E: simulated apt failure' >&2
    exit 100
    ;;
esac
simulate=no
action=
for arg in "$@"; do
  [ "$arg" = -s ] && simulate=yes
  case $arg in
    update|install|upgrade|remove) action=$arg ;;
  esac
done
if [ "$simulate" = yes ]; then
  count=0
  [ -f "$FAKE_UPGRADES_FILE" ] && count=$(cat "$FAKE_UPGRADES_FILE")
  printf '%s upgraded, 0 newly installed, 0 to remove.\n' "${count:-0}"
  exit 0
fi
case $action in
  install)
    for arg in "$@"; do
      if [ "$arg" = kaadzos-desktop ]; then
        cat "$FAKE_CANDIDATE_FILE" > "$FAKE_VERSION_FILE"
      fi
    done
    ;;
  upgrade)
    printf '0\n' > "$FAKE_UPGRADES_FILE"
    ;;
esac
exit 0
EOF
chmod +x "$bin/apt-get"

reset() {
  : > "$log"
  mkdir -p "$XDG_CACHE_HOME/kaadzos"
  rm -f "$state"
  printf '%s' "${1:-0.5.7}" > "$FAKE_VERSION_FILE"
  printf '%s' "${2:-0.5.7}" > "$FAKE_CANDIDATE_FILE"
  printf '%s\n' "${3:-0}" > "$FAKE_UPGRADES_FILE"
  unset FAKE_APT_MODE FAKE_INSTALLER FAKE_SUDO_SILENT
}

state_value() {
  [ -r "$state" ] || return 0
  sed -n "s/^$1=//p" "$state" | head -n 1
}

echo "== check finds a newer desktop version =="
reset 0.5.7 0.5.10 3
"$helper" check || fail "check failed"
test "$(state_value status)" = update-available \
  || fail "status is not update-available: $(state_value status)"
test "$(state_value installed_version)" = 0.5.7 \
  || fail "the installed version is wrong: $(state_value installed_version)"
test "$(state_value latest_version)" = 0.5.10 \
  || fail "the candidate version is wrong: $(state_value latest_version)"
test "$(state_value upgrade_count)" = 3 \
  || fail "the upgrade count is wrong: $(state_value upgrade_count)"
test -n "$(state_value checked_at)" || fail "the state file has no timestamp"
grep -q 'apt-get \[update\]' "$log" || fail "check must refresh the lists"

echo "== version compare follows dpkg order =="
reset 0.5.9 0.5.10 0
"$helper" check || fail "check failed for 0.5.9 -> 0.5.10"
test "$(state_value status)" = update-available \
  || fail "0.5.10 must be newer than 0.5.9"
reset 0.5.10 0.5.9 0
"$helper" check || fail "check failed for 0.5.10 -> 0.5.9"
test "$(state_value status)" = up-to-date \
  || fail "0.5.9 must not replace 0.5.10"

echo "== up to date =="
reset 0.5.7 0.5.7 0
"$helper" check || fail "check failed when up to date"
test "$(state_value status)" = up-to-date \
  || fail "status is not up-to-date: $(state_value status)"
case $(state_value message) in
  *'up to date'*) ;;
  *) fail "the up-to-date message is wrong: $(state_value message)" ;;
esac

echo "== other upgrades are counted without a new desktop =="
reset 0.5.7 0.5.7 4
"$helper" check || fail "check failed with package upgrades"
test "$(state_value upgrade_count)" = 4 || fail "the count must be 4"
test "$(state_value status)" = up-to-date || fail "the desktop is up to date"

echo "== offline apt is an error, not an update =="
reset 0.5.7 0.5.8 0
FAKE_APT_MODE=offline
export FAKE_APT_MODE
if "$helper" check; then
  fail "check must fail when apt-get update fails"
fi
test "$(state_value status)" = error \
  || fail "an offline check must write status=error"
unset FAKE_APT_MODE

echo "== install upgrades the desktop and the base =="
reset 0.5.7 0.5.8 2
"$helper" install || fail "install failed"
test "$(state_value status)" = installed \
  || fail "status is not installed: $(state_value status)"
test "$(state_value installed_version)" = 0.5.8 \
  || fail "the desktop version was not updated: $(state_value installed_version)"
case $(state_value message) in
  *'Restart to finish'*'reboot'*) ;;
  *) fail "a base upgrade must ask for a reboot: $(state_value message)" ;;
esac
grep -q 'apt-get \[install\] \[-y\]' "$log" \
  || fail "install must run apt-get install -y"
grep -q '\[kaadzos-desktop\]' "$log" || fail "the desktop package was not named"
grep -Fq 'Dpkg::Options::=--force-confold' "$log" \
  || fail "install must keep the existing configuration files"
grep -q 'apt-get \[upgrade\] \[-y\]' "$log" \
  || fail "install must upgrade the base packages"

echo "== a desktop-only update asks for a new login =="
reset 0.5.7 0.5.8 0
"$helper" install || fail "install failed"
test "$(state_value status)" = installed || fail "the update was not installed"
case $(state_value message) in
  *'log out and back in'*) ;;
  *) fail "a desktop update must ask for a login: $(state_value message)" ;;
esac

echo "== up-to-date install changes nothing =="
reset 0.5.7 0.5.7 0
"$helper" install || fail "install failed when up to date"
test "$(state_value status)" = up-to-date || fail "install must report up to date"
if grep -q 'apt-get \[upgrade\]' "$log"; then
  fail "an up-to-date install must not upgrade anything"
fi

echo "== a failed install writes an error =="
reset 0.5.7 0.5.8 2
FAKE_APT_MODE=fail
export FAKE_APT_MODE
if "$helper" install; then
  fail "install must fail when apt-get fails"
fi
test "$(state_value status)" = error || fail "a failed install must set status=error"
unset FAKE_APT_MODE

echo "== the installer blocks an update =="
reset 0.5.7 0.5.8 2
FAKE_INSTALLER=yes
export FAKE_INSTALLER
if "$helper" install; then
  fail "install must refuse while the installer runs"
fi
test -z "$(state_value status)" || fail "a refused install must not write a status"
if grep -q 'apt-get \[install\]' "$log"; then
  fail "a refused install must not call apt-get install"
fi
unset FAKE_INSTALLER

echo "== notify is quiet when up to date =="
reset 0.5.7 0.5.7 0
"$helper" check || fail "check failed"
: > "$log"
"$helper" notify || fail "notify failed when up to date"
if grep -q 'notify-send' "$log"; then
  fail "notify must do nothing when up to date"
fi

echo "== notify announces an available update =="
reset 0.5.7 0.5.8 0
"$helper" check || fail "check failed"
: > "$log"
"$helper" notify || fail "notify failed with an update"
grep -q 'notify-send.*\[KaadzOS 0.5.8 is ready\]' "$log" \
  || fail "notify must name the new version: $(cat "$log")"
grep -q 'Settings > Updates' "$log" \
  || fail "notify must say where to install the update"

echo "== the login check never prompts and never reboots =="
if command -v timeout >/dev/null 2>&1; then
  # The daemon only runs on an installed system.
  : > "$tmp/installed-marker"
  export KAADZOS_INSTALLED_MARKER="$tmp/installed-marker"
  reset 0.5.7 0.5.8 0
  FAKE_SUDO_SILENT=yes KAADZOS_UPDATE_DELAY=0 KAADZOS_UPDATE_INTERVAL=60 \
    timeout 10 "$helper" daemon >/dev/null 2>&1 || true
  if grep -q 'apt-get \[update\]' "$log"; then
    fail "the login check must not run apt-get update"
  fi
  if grep -q 'apt-get \[upgrade\]' "$log"; then
    fail "the login check must not upgrade base packages"
  fi
  # A normal desktop login is not root and has no passwordless sudo, so it
  # keeps the result from the check and shows a notification instead.
  if [ "$(id -u)" = 0 ]; then
    test "$(state_value status)" = update-available \
      || fail "the login check must stop at a notification for root"
    if grep -q 'apt-get \[install\]' "$log"; then
      fail "the login check must not install as root"
    fi
  else
    test "$(state_value status)" = installed \
      || fail "the login check must install a silent desktop update"
    grep -q 'desktop updated' "$log" \
      || fail "the login check must notify the user"
  fi
  grep -q 'notify-send' "$log" || fail "the login check must notify the user"
  sleep 1
else
  echo "notice: timeout is absent; the login check was not run"
fi

echo "== the live session never updates itself =="
if command -v timeout >/dev/null 2>&1; then
  reset 0.5.7 0.5.8 0
  KAADZOS_INSTALLED_MARKER="$tmp/absent-marker" KAADZOS_UPDATE_DELAY=0 \
    timeout 5 "$helper" daemon >/dev/null 2>&1 || true
  test -z "$(state_value status)" || fail "the live session must not check"
  if grep -q 'apt-get' "$log"; then
    fail "the live session must not run apt-get"
  fi
fi

echo "== the helper never reboots, logs out or edits user files =="
if grep -Eq '^[[:space:]]*(reboot|poweroff|shutdown|systemctl|swaymsg)' "$helper"; then
  fail "kaadzos-update must never reboot or log out"
fi
if grep -Eq '>>?[[:space:]]*[^ ]*(sway/config\.d|settings\.conf|theme\.conf)' \
    "$helper"; then
  fail "kaadzos-update must not write the user's configuration"
fi

echo "update test passed"
