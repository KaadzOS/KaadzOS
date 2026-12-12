#!/bin/sh
# Functional checks for kaadzos-network without a real Wi-Fi adapter.
# nmcli, zenity, timeout and the editor are fakes first in PATH; the helper
# must never touch the host session and must pass values as argv, never eval.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-network"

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
  FAKE_ZENITY_CANCEL=0
  FAKE_ZENITY_CHOICE=
  FAKE_ZENITY_SSID=
  FAKE_ZENITY_ENTRY=
  FAKE_ZENITY_HIDDEN_SSID=
  FAKE_ZENITY_QUESTION=1
  export FAKE_NMCLI_STATE FAKE_NMCLI_WIFI FAKE_NMCLI_ACTIVE \
    FAKE_NMCLI_NO_WIFI FAKE_NMCLI_NO_NETWORKS FAKE_NMCLI_CONNECT_FAIL \
    FAKE_ZENITY_CANCEL FAKE_ZENITY_CHOICE FAKE_ZENITY_SSID \
    FAKE_ZENITY_ENTRY FAKE_ZENITY_HIDDEN_SSID FAKE_ZENITY_QUESTION
}

dash -n "$helper" || fail "kaadzos-network does not parse as POSIX sh"
if grep -Eq '^[[:space:]]*eval[[:space:]]' "$helper"; then
  fail "kaadzos-network must not use eval"
fi

# A WPA network: the list is deduplicated, connected first, and the password
# reaches the connect call as argv. A leading-dash SSID is refused before it
# can be mistaken for an option.
reset_fakes
FAKE_ZENITY_SSID=HomeNet
FAKE_ZENITY_ENTRY=s3cret
export FAKE_ZENITY_SSID FAKE_ZENITY_ENTRY
run connect
expect 'nmcli [device] [wifi] [connect] [HomeNet] [password] [s3cret] [ifname] [wlan0]'
expect '[* HomeNet]'
expect '[82%]'
if [ "$(grep -o '\[\* HomeNet\]' "$log" | wc -l)" -ne 1 ]; then
  fail "duplicate SSIDs must be listed once"
fi
if grep -Fq '[-oops]' "$log"; then
  fail "a leading-dash SSID must not reach the picker"
fi

# An open network must not prompt for or pass a password.
reset_fakes
FAKE_ZENITY_SSID='Cafe Open'
FAKE_ZENITY_ENTRY=ignored
export FAKE_ZENITY_SSID FAKE_ZENITY_ENTRY
run connect
expect 'nmcli [device] [wifi] [connect] [Cafe Open] [ifname] [wlan0]'
if grep -Fq 'zenity [--entry]' "$log"; then
  fail "an open network prompted for a password"
fi

# Some NetworkManager versions leave SECURITY blank for an open AP. The empty
# column must not shift the SSID out of the map or prompt for a password.
reset_fakes
FAKE_ZENITY_SSID='Open Empty'
FAKE_ZENITY_ENTRY=ignored
export FAKE_ZENITY_SSID FAKE_ZENITY_ENTRY
run connect
expect 'nmcli [device] [wifi] [connect] [Open Empty] [ifname] [wlan0]'
if grep -Fq 'zenity [--entry]' "$log"; then
  fail "an open network with empty SECURITY prompted for a password"
fi

# Cancelling the picker must leave NetworkManager alone.
reset_fakes
FAKE_ZENITY_CANCEL=1
export FAKE_ZENITY_CANCEL
run connect
if grep -Fq 'nmcli [device] [wifi] [connect]' "$log"; then
  fail "a cancelled picker still tried to connect"
fi

# No adapter is a clear dialog, not a silent no-op.
reset_fakes
FAKE_NMCLI_NO_WIFI=1
export FAKE_NMCLI_NO_WIFI
: > "$log"
if "$helper" connect >/dev/null 2>&1; then
  fail "kaadzos-network connect should fail without a Wi-Fi adapter"
fi
expect 'zenity [--error]'
if grep -Fq 'nmcli [device] [wifi] [connect]' "$log"; then
  fail "a machine without Wi-Fi still tried to connect"
fi

# Hidden networks use the SSID prompt and the hidden flag.
reset_fakes
FAKE_ZENITY_CHOICE=__hidden__
FAKE_ZENITY_HIDDEN_SSID=HiddenNet
FAKE_ZENITY_ENTRY=hiddenpass
export FAKE_ZENITY_CHOICE FAKE_ZENITY_HIDDEN_SSID FAKE_ZENITY_ENTRY
run connect
expect 'nmcli [device] [wifi] [connect] [HiddenNet] [password] [hiddenpass] [hidden] [yes] [ifname] [wlan0]'

# The installer preflight opens the network list directly, like the network
# page of a Windows or macOS setup. The cancel button installs offline, an
# already-connected machine is left alone, and so is one without a Wi-Fi card.
reset_fakes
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

# Status, radio toggle, editor and menu dispatch.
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

reset_fakes
FAKE_ZENITY_CHOICE='Network: status'
export FAKE_ZENITY_CHOICE
run menu
expect 'zenity [--text-info] [--title=Network]'

if "$helper" nonsense >/dev/null 2>&1; then
  fail "an unknown action must be rejected"
fi

[ "$failed" -eq 0 ] || exit 1
echo "network actions are valid"
