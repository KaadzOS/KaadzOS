#!/bin/sh
# Functional checks for the GTK Bluetooth page and the kaadzos-bluetooth
# helper with a fake bluetoothctl. No adapter or daemon is touched.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-bluetooth"
gui="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-bluetooth-gui.py"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
home="$tmp/home"
log="$tmp/commands.log"
mkdir -p "$bin" "$home"

export HOME="$home"
export TMPDIR="$tmp"
export KAADZOS_TEST_LOG="$log"
export PATH="$bin:$PATH"
unset WAYLAND_DISPLAY DISPLAY 2>/dev/null || true

cat > "$bin/bluetoothctl" <<'EOF'
#!/bin/sh
{
  printf 'bluetoothctl'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"

case "${1:-}" in
  list)
    [ "${FAKE_BT_ADAPTER:-1}" = 1 ] || exit 0
    printf 'Controller 11:22:33:44:55:66 kaadzos-box\n'
    exit 0
    ;;
  show)
    [ "${FAKE_BT_ADAPTER:-1}" = 1 ] || exit 1
    printf 'Controller 11:22:33:44:55:66\n'
    printf '\tPowered: %s\n' "${FAKE_BT_POWERED:-yes}"
    exit 0
    ;;
  devices)
    cat <<'DEV'
Device AA:AA:AA:AA:AA:01 Phone
Device BB:BB:BB:BB:BB:02 Headphones
Device CC:CC:CC:CC:CC:03 Speaker
DEV
    exit 0
    ;;
  info)
    case "${2:-}" in
      AA:AA:AA:AA:AA:01) printf '\tPaired: yes\n\tConnected: yes\n' ;;
      BB:BB:BB:BB:BB:02) printf '\tPaired: yes\n\tConnected: no\n' ;;
      *) printf '\tPaired: no\n\tConnected: no\n' ;;
    esac
    exit 0
    ;;
  "--timeout")
    printf 'Discovery started\n'
    exit 0
    ;;
  pair|connect|disconnect|remove)
    if [ "${FAKE_BT_ACTION_FAIL:-0}" = 1 ]; then
      printf 'Failed to %s device\n' "$1"
      exit 1
    fi
    printf 'Successful\n'
    exit 0
    ;;
  power)
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
EOF
chmod +x "$bin/bluetoothctl"

cat > "$bin/blueman-manager" <<'EOF'
#!/bin/sh
printf 'blueman-manager\n' >> "$KAADZOS_TEST_LOG"
EOF
chmod +x "$bin/blueman-manager"

cat > "$bin/bt-gui" <<'EOF'
#!/bin/sh
{
  printf 'bt-gui'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
EOF
chmod +x "$bin/bt-gui"

cat > "$bin/notify-send" <<'EOF'
#!/bin/sh
printf 'notify-send\n' >> "$KAADZOS_TEST_LOG"
EOF
chmod +x "$bin/notify-send"

write_logger() {
  name=$1
  cat > "$bin/$name" <<EOF
#!/bin/sh
printf '%s\n' '$name' >> "\$KAADZOS_TEST_LOG"
EOF
  chmod +x "$bin/$name"
}
write_logger foot

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

expect() {
  grep -Fq -- "$1" "$log" || {
    fail "expected command: $1"
    sed 's/^/  got: /' "$log" >&2
  }
}

dash -n "$helper" || fail "kaadzos-bluetooth does not parse as POSIX sh"
python3 - "$gui" <<'PY' || fail "kaadzos-bluetooth-gui.py does not parse as Python"
import ast, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    ast.parse(handle.read(), sys.argv[1])
PY

# Every bluetoothctl call in the page is bounded, like the shell helper.
grep -q 'BT_TIMEOUT = 10' "$gui" \
  || fail "the Bluetooth page must set a bluetoothctl timeout"
grep -q 'timeout=timeout' "$gui" \
  || fail "the Bluetooth page must pass a timeout to bluetoothctl"

# The helper opens the GTK page from the normal entry points, and keeps
# blueman-manager as the fallback when no display/GTK is available.
: > "$log"
KAADZOS_BLUETOOTH_GUI="$bin/bt-gui"
KAADZOS_PYTHON=/bin/sh
export KAADZOS_BLUETOOTH_GUI KAADZOS_PYTHON
"$helper" manager >/dev/null 2>&1 || fail "kaadzos-bluetooth manager exited nonzero"
expect 'bt-gui [manager]'
if grep -Fq 'blueman-manager' "$log"; then
  fail "the helper must prefer the GTK page over Blueman"
fi

: > "$log"
unset KAADZOS_BLUETOOTH_GUI KAADZOS_PYTHON 2>/dev/null || true
"$helper" manager >/dev/null 2>&1 || fail "kaadzos-bluetooth fallback exited nonzero"
expect 'blueman-manager'

# The toggle used by Waybar and the Super+X binding stays in the helper.
: > "$log"
"$helper" toggle >/dev/null 2>&1 || fail "kaadzos-bluetooth toggle exited nonzero"
expect 'bluetoothctl [power] [off]'

FAKE_BT_POWERED=no
export FAKE_BT_POWERED
: > "$log"
"$helper" toggle >/dev/null 2>&1 || fail "kaadzos-bluetooth toggle on exited nonzero"
expect 'bluetoothctl [power] [on]'
unset FAKE_BT_POWERED

# --------------------------------------------------- GTK page list/state logic
: > "$log"
out=$(python3 "$gui" --list 2>/dev/null) || fail "bluetooth GUI --list exited nonzero"
for line in \
  'btctl=yes' \
  'adapter=11:22:33:44:55:66' \
  'name=kaadzos-box' \
  'powered=yes' \
  'dev=connected	AA:AA:AA:AA:AA:01	Phone' \
  'dev=paired	BB:BB:BB:BB:BB:02	Headphones' \
  'dev=nearby	CC:CC:CC:CC:CC:03	Speaker'; do
  if ! printf '%s\n' "$out" | grep -Fq -- "$line"; then
    fail "bluetooth GUI --list is missing: $line"
    printf '%s\n' "$out" | sed 's/^/  got: /' >&2
  fi
done

# No adapter: a clear state, not a hang or an error crash.
FAKE_BT_ADAPTER=0
export FAKE_BT_ADAPTER
out=$(python3 "$gui" --list 2>/dev/null || true)
printf '%s\n' "$out" | grep -Fq 'error=No Bluetooth adapter' \
  || fail "the Bluetooth page must report a missing adapter"
printf '%s\n' "$out" | grep -Fq 'adapter=none' \
  || fail "the Bluetooth page must show no adapter"

# Power state is read from bluetoothctl show.
FAKE_BT_ADAPTER=1
FAKE_BT_POWERED=no
export FAKE_BT_ADAPTER FAKE_BT_POWERED
out=$(python3 "$gui" --list 2>/dev/null || true)
printf '%s\n' "$out" | grep -Fq 'powered=no' \
  || fail "the Bluetooth page must read the adapter power state"
unset FAKE_BT_POWERED

# Pair, connect, disconnect, remove and power send the right bluetoothctl
# commands as argv.
for action in pair connect disconnect remove; do
  : > "$log"
  python3 "$gui" --action "$action" AA:AA:AA:AA:AA:01 >/dev/null 2>&1 \
    || fail "bluetooth GUI --action $action exited nonzero"
  expect "bluetoothctl [$action] [AA:AA:AA:AA:AA:01]"
done

: > "$log"
python3 "$gui" --action power-on >/dev/null 2>&1 \
  || fail "bluetooth GUI --action power-on exited nonzero"
expect 'bluetoothctl [power] [on]'

: > "$log"
python3 "$gui" --action scan >/dev/null 2>&1 \
  || fail "bluetooth GUI --action scan exited nonzero"
expect 'bluetoothctl [--timeout] [8] [scan] [on]'

if python3 "$gui" --action pair 'not-a-mac' >/dev/null 2>&1; then
  fail "the Bluetooth page must reject a bad device address"
fi
if grep -Fq 'bluetoothctl [pair] [not-a-mac]' "$log"; then
  fail "a bad device address must not reach bluetoothctl"
fi

# A failed action reports the error instead of claiming success.
FAKE_BT_ACTION_FAIL=1
export FAKE_BT_ACTION_FAIL
out=$(python3 "$gui" --action connect AA:AA:AA:AA:AA:01 2>&1) \
  && fail "a failed Bluetooth action must exit nonzero"
printf '%s\n' "$out" | grep -Fq 'Failed' \
  || fail "a failed Bluetooth action must keep its error text"
unset FAKE_BT_ACTION_FAIL

# A machine without bluetoothctl reports BlueZ missing.
mv "$bin/bluetoothctl" "$bin/bluetoothctl.off"
out=$(python3 "$gui" --list 2>/dev/null || true)
printf '%s\n' "$out" | grep -Fq 'error=BlueZ (bluetoothctl) is not installed.' \
  || fail "the Bluetooth page must report missing bluetoothctl"
mv "$bin/bluetoothctl.off" "$bin/bluetoothctl"

# No optional command and no display: the helper still exits cleanly.
: > "$log"
saved_path=$PATH
rm -f "$bin"/*
PATH="$bin"
export PATH
"$helper" toggle >/dev/null 2>&1 || fail "a missing bluetoothctl must not crash the helper"
PATH="$saved_path"
export PATH

if "$helper" nonsense >/dev/null 2>&1; then
  fail "an unknown Bluetooth action must be rejected"
fi

[ "$failed" -eq 0 ] || exit 1
echo "bluetooth page actions are valid"
