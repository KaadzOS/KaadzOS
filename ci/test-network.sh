#!/bin/sh
# Functional checks for kaadzos-network without a real Wi-Fi adapter.
# nmcli, zenity, timeout and the editor are fakes first in PATH; the helper
# must never touch the host session and must pass values as argv, never eval.
# The normal entry points open the GTK window (kaadzos-network-gui.py), whose
# list and connect logic is checked with the same fake nmcli.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-network"
gui="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-network-gui.py"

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

write_logger() {
  name=$1
  cat > "$bin/$name" <<EOF
#!/bin/sh
{
  printf '%s' '$name'
  for arg in "\$@"; do printf ' [%s]' "\$arg"; done
  printf '\\n'
} >> "\$KAADZOS_TEST_LOG"
EOF
  chmod +x "$bin/$name"
}

write_logger nm-connection-editor

cat > "$bin/timeout" <<'EOF'
#!/bin/sh
[ "$#" -ge 1 ] || exit 2
shift
exec "$@"
EOF
chmod +x "$bin/timeout"

cat > "$bin/nmcli" <<'EOF'
#!/bin/sh
{
  printf 'nmcli'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"

if [ "${FAKE_NMCLI_OFFLINE:-0}" = 1 ]; then
  for arg in "$@"; do
    case $arg in
      general|list|status|show) printf 'Error: NetworkManager is not running.\n' >&2; exit 8 ;;
    esac
  done
fi

case "$*" in
  *"-g STATE general"*)
    printf '%s\n' "${FAKE_NMCLI_STATE:-disconnected}"
    exit 0
    ;;
  *"-g WIFI general"*)
    printf '%s\n' "${FAKE_NMCLI_WIFI:-enabled}"
    exit 0
    ;;
  *"-g NAME,TYPE connection show --active"*)
    printf '%s\n' "${FAKE_NMCLI_ACTIVE:-}"
    exit 0
    ;;
  *"-g DEVICE,TYPE device status"*)
    if [ "${FAKE_NMCLI_NO_WIFI:-0}" = 1 ]; then
      printf 'eth0:ethernet\n'
    else
      printf 'wlan0:wifi\neth0:ethernet\n'
    fi
    exit 0
    ;;
  *"device wifi rescan"*)
    exit 0
    ;;
  *"-m multiline"*"device wifi list"*)
    [ "${FAKE_NMCLI_NO_NETWORKS:-0}" = 1 ] && exit 0
    cat <<'LIST'
IN-USE:                                   *
SSID:                                    HomeNet
SIGNAL:                                  82
SECURITY:                                WPA2

IN-USE:                                   
SSID:                                    Cafe Open
SIGNAL:                                  55
SECURITY:                                --

IN-USE:                                   
SSID:                                    Open Empty
SIGNAL:                                  30
SECURITY:

IN-USE:                                   
SSID:                                    HomeNet
SIGNAL:                                  40
SECURITY:                                WPA2

IN-USE:                                   
SSID:                                    Corp
SIGNAL:                                  70
SECURITY:                                WPA2 802.1X

IN-USE:                                   
SSID:                                    -oops
SIGNAL:                                  20
SECURITY:                                WPA2

LIST
    exit 0
    ;;
  *"device wifi connect"*)
    if [ "${FAKE_NMCLI_CONNECT_FAIL:-0}" = 1 ]; then
      printf 'Error: Connection activation failed.\n' >&2
      exit 1
    fi
    printf "Device '%s' successfully activated.\n" "${FAKE_NMCLI_DEVICE:-wlan0}"
    exit 0
    ;;
  *"device disconnect"*)
    exit 0
    ;;
  *"radio wifi off"*|*"radio wifi on"*)
    exit 0
    ;;
  *"device status"*)
    printf 'DEVICE TYPE STATE CONNECTION\nwlan0 wifi disconnected --\neth0 ethernet unavailable --\n'
    exit 0
    ;;
  *"connection show --active"*)
    printf 'NAME TYPE DEVICE\n'
    exit 0
    ;;
  *)
    exit 0
    ;;
esac
EOF
chmod +x "$bin/nmcli"

cat > "$bin/zenity" <<'EOF'
#!/bin/sh
# A dialog text can contain newlines; keep one log line per call, and write it
# with a single printf so a background dialog cannot interleave with nmcli.
line=zenity
for arg in "$@"; do
  line="$line [$(printf '%s' "$arg" | tr '\n' ' ')]"
done
printf '%s\n' "$line" >> "$KAADZOS_TEST_LOG"

[ "${FAKE_ZENITY_CANCEL:-0}" = 1 ] && exit 1

mode=
for arg in "$@"; do
  case $arg in
    --list|--entry|--question|--info|--error|--text-info) mode=$arg ;;
  esac
done

case $mode in
  --list)
    if [ -n "${FAKE_ZENITY_CHOICE:-}" ]; then
      printf '%s\n' "$FAKE_ZENITY_CHOICE"
      exit 0
    fi
    want=${FAKE_ZENITY_SSID:-}
    if [ -n "$want" ]; then
      prev=
      for arg in "$@"; do
        if [ "$arg" = "$want" ] || [ "$arg" = "* $want" ]; then
          printf '%s\n' "$prev"
          exit 0
        fi
        prev=$arg
      done
    fi
    exit 1
    ;;
  --entry)
    case "$*" in
      *"Hidden Wi-Fi"*) printf '%s\n' "${FAKE_ZENITY_HIDDEN_SSID:-}" ;;
      *) printf '%s\n' "${FAKE_ZENITY_ENTRY:-}" ;;
    esac
    exit 0
    ;;
  --question)
    [ "${FAKE_ZENITY_QUESTION:-1}" = 0 ] && exit 0
    exit 1
    ;;
  *)
    exit 0
    ;;
esac
EOF
chmod +x "$bin/zenity"

# The GTK window stub records that the helper handed over to the GUI.
cat > "$bin/network-gui" <<'EOF'
#!/bin/sh
{
  printf 'network-gui'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
EOF
chmod +x "$bin/network-gui"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

run() {
  : > "$log"
  "$helper" "$@" >/dev/null 2>&1 || fail "kaadzos-network $* exited nonzero"
}

expect() {
  grep -Fq -- "$1" "$log" || {
    fail "expected command: $1"
    sed 's/^/  got: /' "$log" >&2
  }
}

reset_fakes() {
  FAKE_NMCLI_STATE=disconnected
  FAKE_NMCLI_WIFI=enabled
  FAKE_NMCLI_ACTIVE=
  FAKE_NMCLI_NO_WIFI=0
  FAKE_NMCLI_NO_NETWORKS=0
  FAKE_NMCLI_CONNECT_FAIL=0
  FAKE_NMCLI_OFFLINE=0
  FAKE_ZENITY_CANCEL=0
  FAKE_ZENITY_CHOICE=
  FAKE_ZENITY_SSID=
  FAKE_ZENITY_ENTRY=
  FAKE_ZENITY_HIDDEN_SSID=
  FAKE_ZENITY_QUESTION=1
  export FAKE_NMCLI_STATE FAKE_NMCLI_WIFI FAKE_NMCLI_ACTIVE \
    FAKE_NMCLI_NO_WIFI FAKE_NMCLI_NO_NETWORKS FAKE_NMCLI_CONNECT_FAIL \
    FAKE_NMCLI_OFFLINE FAKE_ZENITY_CANCEL FAKE_ZENITY_CHOICE \
    FAKE_ZENITY_SSID FAKE_ZENITY_ENTRY FAKE_ZENITY_HIDDEN_SSID \
    FAKE_ZENITY_QUESTION
  unset KAADZOS_NETWORK_GUI KAADZOS_PYTHON 2>/dev/null || true
}

dash -n "$helper" || fail "kaadzos-network does not parse as POSIX sh"
if grep -Eq '^[[:space:]]*eval[[:space:]]' "$helper"; then
  fail "kaadzos-network must not use eval"
fi
python3 - "$gui" <<'PY' || fail "kaadzos-network-gui.py does not parse as Python"
import ast, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    ast.parse(handle.read(), sys.argv[1])
PY

# ------------------------------------------------------------ GTK entry points
# The default, menu and connect actions open the GTK window, not a zenity list.
reset_fakes
KAADZOS_NETWORK_GUI="$bin/network-gui"
KAADZOS_PYTHON=/bin/sh
export KAADZOS_NETWORK_GUI KAADZOS_PYTHON
for action in '' menu connect wifi; do
  : > "$log"
  if [ -z "$action" ]; then
    "$helper" >/dev/null 2>&1 || fail "kaadzos-network exited nonzero"
  else
    run "$action"
  fi
  expect 'network-gui'
done
if grep -Fq 'zenity [--list]' "$log"; then
  fail "the user-facing entry point must not open the zenity list"
fi

# Without python3-gi or a display, the old zenity list is still the fallback.
reset_fakes
KAADZOS_NETWORK_GUI="$bin/missing-gui"
KAADZOS_PYTHON=/bin/sh
export KAADZOS_NETWORK_GUI KAADZOS_PYTHON
FAKE_ZENITY_CANCEL=1
export FAKE_ZENITY_CANCEL
run menu
expect 'zenity [--list] [--title=Wi-Fi]'

# ------------------------------------------------------------ GUI list logic
# The GTK module's pure helpers run against the same fake nmcli.
export FAKE_NMCLI_STATE=connected
export FAKE_NMCLI_ACTIVE='HomeNet 802-11-wireless  wlan0'
out=$(python3 "$gui" --list 2>/dev/null) || fail "network GUI --list exited nonzero"
for line in \
  'nmcli=yes' \
  'device=wlan0' \
  'radio=enabled' \
  'state=connected' \
  'active=HomeNet 802-11-wireless  wlan0' \
  'net=connected	82%	WPA2	HomeNet' \
  'net=nearby	70%	WPA2 802.1X	Corp' \
  'net=nearby	55%	Open	Cafe Open' \
  'net=nearby	30%	Open	Open Empty'; do
  if ! printf '%s\n' "$out" | grep -Fq -- "$line"; then
    fail "network GUI --list is missing: $line"
    printf '%s\n' "$out" | sed 's/^/  got: /' >&2
  fi
done
if [ "$(printf '%s\n' "$out" | grep -c '^net=.*HomeNet')" -ne 1 ]; then
  fail "the GUI list must show duplicate SSIDs once"
fi
if printf '%s\n' "$out" | grep -Fq -- '-oops'; then
  fail "a leading-dash SSID must not reach the GUI list"
fi

# No adapter, radio off and an unreachable NetworkManager are clear states.
reset_fakes
FAKE_NMCLI_NO_WIFI=1
export FAKE_NMCLI_NO_WIFI
out=$(python3 "$gui" --list 2>/dev/null || true)
printf '%s\n' "$out" | grep -Fq 'error=No Wi-Fi adapter' \
  || fail "the GUI must report a missing Wi-Fi adapter"

reset_fakes
FAKE_NMCLI_WIFI=disabled
export FAKE_NMCLI_WIFI
out=$(python3 "$gui" --list 2>/dev/null || true)
printf '%s\n' "$out" | grep -Fq 'error=Wi-Fi is turned off' \
  || fail "the GUI must report a disabled Wi-Fi radio"

reset_fakes
FAKE_NMCLI_OFFLINE=1
export FAKE_NMCLI_OFFLINE
out=$(python3 "$gui" --list 2>/dev/null || true)
printf '%s\n' "$out" | grep -Fq 'error=' \
  || fail "the GUI must report an unreachable NetworkManager"

# The GUI's connect helper passes the SSID and password as argv, never a shell.
reset_fakes
python3 - "$gui" <<'PY' || fail "the GUI connect helper is wrong"
import importlib.util
import os
import sys

spec = importlib.util.spec_from_file_location("network_gui", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

log = os.environ["KAADZOS_TEST_LOG"]
open(log, "w").close()
ok, message = module.connect("wlan0", "HomeNet", "s3cret")
if not ok:
    raise SystemExit("connect failed: %s" % message)
with open(log, encoding="utf-8") as handle:
    text = handle.read()
if ("nmcli [device] [wifi] [connect] [HomeNet] [password] [s3cret] "
        "[ifname] [wlan0]") not in text:
    raise SystemExit("connect argv is wrong: %r" % text)

open(log, "w").close()
ok, _message = module.connect("wlan0", "Cafe Open")
with open(log, encoding="utf-8") as handle:
    text = handle.read()
if "nmcli [device] [wifi] [connect] [Cafe Open] [ifname] [wlan0]" not in text:
    raise SystemExit("an open network must not pass a password: %r" % text)
if "[password]" in text:
    raise SystemExit("an open network prompted for a password")

ok, _message = module.connect("wlan0", "-oops", "x")
if ok:
    raise SystemExit("a leading-dash SSID must be refused")
if not module.is_open("--") or not module.is_open(""):
    raise SystemExit("empty and -- security must count as open")
if module.is_open("WPA2") or not module.is_enterprise("WPA2 802.1X"):
    raise SystemExit("security detection is wrong")
PY

# A failed connection keeps the error text.
reset_fakes
FAKE_NMCLI_CONNECT_FAIL=1
export FAKE_NMCLI_CONNECT_FAIL
python3 - "$gui" <<'PY' || fail "a failed GUI connect must report the error"
import importlib.util
import sys

spec = importlib.util.spec_from_file_location("network_gui", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
ok, message = module.connect("wlan0", "HomeNet", "bad")
if ok or "Could not connect" not in message:
    raise SystemExit("failed connect message is wrong: %r" % message)
PY

# ------------------------------------------------------- installer preflight
# The installer preflight keeps its zenity list and Install offline button,
# exactly as before; the normal desktop windows open the GTK page instead.
reset_fakes
KAADZOS_NETWORK_GUI="$bin/network-gui"
KAADZOS_PYTHON=/bin/sh
export KAADZOS_NETWORK_GUI KAADZOS_PYTHON
FAKE_ZENITY_SSID=HomeNet
FAKE_ZENITY_ENTRY=s3cret
export FAKE_ZENITY_SSID FAKE_ZENITY_ENTRY
run installer
expect 'zenity [--list] [--title=Wi-Fi]'
expect '[--cancel-label=Install offline]'
expect 'nmcli [device] [wifi] [connect] [HomeNet] [password] [s3cret] [ifname] [wlan0]'

reset_fakes
FAKE_ZENITY_CANCEL=1
export FAKE_ZENITY_CANCEL
run installer
expect 'zenity [--list] [--title=Wi-Fi]'
if grep -Fq 'nmcli [device] [wifi] [connect]' "$log"; then
  fail "cancelling the installer Wi-Fi list still connected"
fi

reset_fakes
FAKE_NMCLI_STATE=connected
export FAKE_NMCLI_STATE
run installer
if grep -Fq 'zenity [--list]' "$log"; then
  fail "the installer showed the picker even though the network was already connected"
fi

reset_fakes
FAKE_NMCLI_NO_WIFI=1
export FAKE_NMCLI_NO_WIFI
run installer
if grep -Fq 'zenity [--list]' "$log"; then
  fail "the installer showed the picker without a Wi-Fi adapter"
fi

# Hidden-network password flow stays in the zenity fallback for the installer
# path (the GTK GUI uses its own password dialog).
reset_fakes
FAKE_ZENITY_CHOICE=__hidden__
FAKE_ZENITY_HIDDEN_SSID=HiddenNet
FAKE_ZENITY_ENTRY=hiddenpass
export FAKE_ZENITY_CHOICE FAKE_ZENITY_HIDDEN_SSID FAKE_ZENITY_ENTRY
KAADZOS_NETWORK_GUI="$bin/missing-gui"
export KAADZOS_NETWORK_GUI
FAKE_ZENITY_CANCEL=1
export FAKE_ZENITY_CANCEL
run menu

# Status, radio toggle and editor dispatch stay in the shell helper.
reset_fakes
run status
expect 'nmcli [-f] [DEVICE,TYPE,STATE,CONNECTION] [device] [status]'
expect 'zenity [--text-info] [--title=Network]'

reset_fakes
run toggle
expect 'nmcli [radio] [wifi] [off]'
FAKE_NMCLI_WIFI=disabled
export FAKE_NMCLI_WIFI
run toggle
expect 'nmcli [radio] [wifi] [on]'

reset_fakes
run advanced
expect 'nm-connection-editor'

if "$helper" nonsense >/dev/null 2>&1; then
  fail "an unknown action must be rejected"
fi

[ "$failed" -eq 0 ] || exit 1
echo "network actions are valid"
