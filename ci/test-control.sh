#!/bin/sh
# Functional checks for kaadzos-control without touching the host session.
# Every external command is a fake first in PATH; the helper must call only
# the fake, which records its arguments. This exercises the graphical pages
# (Wi-Fi, sound, display, Bluetooth, power, session), their sliders, the menu
# dispatch, the confirmation path and the direct action entry points.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-control"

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
printf '%s %s\\n' "$name" "\$*" >> "\$KAADZOS_TEST_LOG"
EOF
  chmod +x "$bin/$name"
}

for command in wpctl brightnessctl systemctl swaylock swaymsg pavucontrol \
               upower nmcli nm-connection-editor kaadzos-bluetooth \
               kaadzos-network kaadzos-screenshot kaadzos-record \
               kaadzos-settings kaadzos-accent notify-send; do
  write_logger "$command"
done

cat > "$bin/powerprofilesctl" <<'EOF'
#!/bin/sh
case ${1:-} in
  get) printf '%s\n' "${FAKE_POWER_PROFILE:-balanced}" ;;
  set) printf 'powerprofilesctl set %s\n' "${2:-}" >> "$KAADZOS_TEST_LOG" ;;
esac
EOF

# A fake battery, so the power page shows its graphical panel.
cat > "$bin/upower" <<'EOF'
#!/bin/sh
case ${1:-} in
  -e) printf '/org/freedesktop/UPower/devices/battery_BAT0\n' ;;
  -i) printf '  state:               discharging\n  percentage:          80%%\n' ;;
esac
EOF

# The fake returns a different answer per window title, so a page can be
# followed by its slider or its radio list in one run.
cat > "$bin/zenity" <<'EOF'
#!/bin/sh
printf 'zenity %s\n' "$*" >> "$KAADZOS_TEST_LOG"
mode=
title=
for arg in "$@"; do
  case $arg in
    --question) mode=question ;;
    --list) mode=list ;;
    --radiolist) mode=radiolist ;;
    --scale) mode=scale ;;
    --title=*) title=${arg#--title=} ;;
  esac
done
answer() {
  printf '%s\n' "$1"
}
case $mode in
  question)
    [ "${FAKE_ZENITY_QUESTION:-1}" = 0 ] && exit 0
    exit 1
    ;;
  list|radiolist)
    [ "${FAKE_ZENITY_CANCEL:-0}" = 1 ] && exit 1
    case $title in
      *"Power profile"*) answer "${FAKE_PROFILE_CHOICE:-}" ;;
      *Power*) answer "${FAKE_POWER_CHOICE:-}" ;;
      *Sound*) answer "${FAKE_SOUND_CHOICE:-}" ;;
      *Display*) answer "${FAKE_DISPLAY_CHOICE:-}" ;;
      *Bluetooth*) answer "${FAKE_BLUETOOTH_CHOICE:-}" ;;
      *Session*) answer "${FAKE_SESSION_CHOICE:-}" ;;
      *Network*) answer "${FAKE_NETWORK_CHOICE:-}" ;;
      *Printers*) answer "${FAKE_HARDWARE_CHOICE:-}" ;;
      *) answer "${FAKE_ZENITY_CHOICE:-}" ;;
    esac
    exit 0
    ;;
  scale)
    printf '%s\n' "${FAKE_ZENITY_SCALE:-60}"
    exit 0
    ;;
esac
exit 0
EOF

cat > "$bin/fuzzel" <<'EOF'
#!/bin/sh
printf 'fuzzel %s\n' "$*" >> "$KAADZOS_TEST_LOG"
printf '%s\n' "${FAKE_FUZZEL_CHOICE:-}"
EOF

chmod +x "$bin/powerprofilesctl" "$bin/zenity" "$bin/fuzzel"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

run() {
  : > "$log"
  "$helper" "$@" >/dev/null 2>&1 || fail "kaadzos-control $* exited nonzero"
}

expect() {
  grep -Fqx -- "$1" "$log" || {
    fail "expected command: $1"
    sed 's/^/  got: /' "$log" >&2
  }
}

dash -n "$helper" || fail "kaadzos-control does not parse as POSIX sh"

run audio-mute
expect 'wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle'

run mic-mute
expect 'wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle'

run volume-up
expect 'wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+'

run volume-down
expect 'wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-'

# The volume page opens a slider and applies the chosen percentage.
FAKE_ZENITY_CHOICE='Sound'
FAKE_SOUND_CHOICE='Sound: volume'
FAKE_ZENITY_SCALE=35
export FAKE_ZENITY_CHOICE FAKE_SOUND_CHOICE FAKE_ZENITY_SCALE
run
expect 'wpctl set-volume @DEFAULT_AUDIO_SINK@ 35%'
if ! grep -Fq 'zenity --scale' "$log"; then
  fail "the sound page must offer a volume slider"
fi

FAKE_SOUND_CHOICE='Sound: mute'
export FAKE_SOUND_CHOICE
run
expect 'wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle'

# The display page opens a brightness slider and applies the percentage.
FAKE_ZENITY_CHOICE='Display'
FAKE_DISPLAY_CHOICE='Display: brightness'
FAKE_ZENITY_SCALE=45
export FAKE_ZENITY_CHOICE FAKE_DISPLAY_CHOICE FAKE_ZENITY_SCALE
run
expect 'brightnessctl set 45%'
if ! grep -Fq 'zenity --scale' "$log"; then
  fail "the display page must offer a brightness slider"
fi

# Wi-Fi is one click away from the control centre and uses the network list.
FAKE_ZENITY_CHOICE='Wi-Fi & Network'
export FAKE_ZENITY_CHOICE
run
expect 'kaadzos-network connect'

FAKE_ZENITY_CHOICE='Network status and advanced'
FAKE_NETWORK_CHOICE='Network: status'
export FAKE_ZENITY_CHOICE FAKE_NETWORK_CHOICE
run
expect 'kaadzos-network status'

# Bluetooth page, power page and the radiolist for the power profile.
FAKE_ZENITY_CHOICE='Bluetooth'
FAKE_BLUETOOTH_CHOICE='Bluetooth: power'
export FAKE_ZENITY_CHOICE FAKE_BLUETOOTH_CHOICE
run
expect 'kaadzos-bluetooth toggle'

FAKE_ZENITY_CHOICE='Power'
FAKE_POWER_CHOICE='Power: profile'
FAKE_PROFILE_CHOICE=performance
export FAKE_ZENITY_CHOICE FAKE_POWER_CHOICE FAKE_PROFILE_CHOICE
run
expect 'powerprofilesctl set performance'

FAKE_POWER_CHOICE='Power: battery'
export FAKE_POWER_CHOICE
run
if ! grep -Fq 'zenity --info' "$log"; then
  fail "the battery row must show a graphical battery panel"
fi

FAKE_ZENITY_CHOICE='Session'
FAKE_SESSION_CHOICE='Session: reboot'
FAKE_ZENITY_QUESTION=0
export FAKE_ZENITY_CHOICE FAKE_SESSION_CHOICE FAKE_ZENITY_QUESTION
run
expect 'systemctl reboot'

FAKE_ZENITY_QUESTION=1
export FAKE_ZENITY_QUESTION
run
if grep -Fq 'systemctl reboot' "$log"; then
  fail "a cancelled restart still called systemctl"
fi

FAKE_POWER_PROFILE=performance
export FAKE_POWER_PROFILE
run power-profile
if ! grep -Fq 'zenity --list --radiolist' "$log"; then
  fail "the power profile entry point must open a graphical list"
fi

FAKE_ZENITY_QUESTION=0
export FAKE_ZENITY_QUESTION
run reboot
expect 'systemctl reboot'

FAKE_ZENITY_QUESTION=1
export FAKE_ZENITY_QUESTION
run poweroff
if grep -Fq 'systemctl poweroff' "$log"; then
  fail "cancelled poweroff still called systemctl"
fi

# Legacy action labels stay dispatchable, so an older binding or search entry
# still works after the pages were reorganised.
FAKE_ZENITY_CHOICE='Audio: mute output'
export FAKE_ZENITY_CHOICE
run
expect 'wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle'

FAKE_ZENITY_CHOICE='Session: lock'
export FAKE_ZENITY_CHOICE
run
expect 'swaylock -f'

FAKE_ZENITY_CHOICE='Printers: manage'
export FAKE_ZENITY_CHOICE
run
expect 'kaadzos-settings printers'

FAKE_ZENITY_CHOICE='Hardware: tools'
export FAKE_ZENITY_CHOICE
run
expect 'kaadzos-settings hardware'

# The accent colour row opens the shared picker.
FAKE_ZENITY_CHOICE='Accent colour'
export FAKE_ZENITY_CHOICE
run
expect 'kaadzos-accent '

FAKE_ZENITY_CHOICE='Network: connections'
export FAKE_ZENITY_CHOICE
run
expect 'kaadzos-network '

run printers
expect 'kaadzos-settings printers'

run hardware
expect 'kaadzos-settings hardware'

run network
expect 'kaadzos-network '

FAKE_SOUND_CHOICE='Sound: mixer'
export FAKE_SOUND_CHOICE
run sound
expect 'pavucontrol '

run wifi
expect 'kaadzos-network connect'

FAKE_ZENITY_CHOICE=''
FAKE_ZENITY_CANCEL=1
export FAKE_ZENITY_CHOICE FAKE_ZENITY_CANCEL
run
if grep -Fq 'wpctl set-' "$log"; then
  fail "cancelled menu still performed an action"
fi

saved_path=$PATH
for stub in "$bin"/*; do
  rm -f "$stub"
done
PATH="$bin"
export PATH
: > "$log"
run audio-mute
run sound
run power-profile
run brightness-up
run night-light
run network
run bluetooth
run reboot
run menu
if [ -s "$log" ]; then
  fail "a missing optional command still produced an action"
  sed 's/^/  got: /' "$log" >&2
fi
PATH="$saved_path"
export PATH

if "$helper" nonsense >/dev/null 2>&1; then
  fail "unknown action must exit nonzero"
fi

[ "$failed" -eq 0 ] || exit 1
echo "control centre actions are valid"
