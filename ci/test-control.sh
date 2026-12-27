#!/bin/sh
# Functional checks for kaadzos-control without touching the host session.
# Every external command is a fake first in PATH; the helper must call only
# the fake, which records its arguments. The window itself is stubbed through
# KAADZOS_GUI, so these checks cover the headless actions behind every page
# row: volume, brightness, Wi-Fi, Bluetooth, the power profile, the session
# confirmation and the state probe.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-control"
gui_file="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-gui.py"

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
export KAADZOS_GUI="$bin/kaadzos-gui"
export KAADZOS_PYTHON="$(command -v python3)"

write_logger() {
  name=$1
  cat > "$bin/$name" <<EOF
#!/bin/sh
printf '%s %s\n' "$name" "\$*" >> "\$KAADZOS_TEST_LOG"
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

# A fake battery, so the power page shows a real value.
cat > "$bin/upower" <<'EOF'
#!/bin/sh
case ${1:-} in
  -e) printf '/org/freedesktop/UPower/devices/battery_BAT0\n' ;;
  -i) printf '  state:               discharging\n  percentage:          80%%\n' ;;
esac
EOF

# The settings window, stubbed: it records the page it was asked to open and
# answers the confirmation dialog from FAKE_CONFIRM (0 = Continue).
cat > "$bin/kaadzos-gui" <<'EOF'
#!/bin/sh
printf 'kaadzos-gui %s\n' "$*" >> "$KAADZOS_TEST_LOG"
case ${1:-} in
  --confirm) exit "${FAKE_CONFIRM:-1}" ;;
esac
exit 0
EOF

chmod +x "$bin/powerprofilesctl" "$bin/upower" "$bin/kaadzos-gui"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

run() {
  : > "$log"
  "$helper" "$@" >/dev/null 2>&1 || fail "kaadzos-control $* exited nonzero"
}

run_fails() {
  : > "$log"
  if "$helper" "$@" >/dev/null 2>&1; then
    fail "kaadzos-control $* must exit nonzero"
  fi
}

wait_for() {
  i=0
  while [ "$i" -lt 30 ]; do
    if grep -Fq -- "$1" "$log"; then
      return 0
    fi
    sleep 0.1
    i=$((i + 1))
  done
  fail "expected command: $1"
  sed 's/^/  got: /' "$log" >&2
}

expect() {
  i=0
  while [ "$i" -lt 40 ]; do
    if grep -Fqx -- "$1" "$log"; then
      return 0
    fi
    sleep 0.05
    i=$((i + 1))
  done
  grep -Fqx -- "$1" "$log" || {
    fail "expected command: $1"
    sed 's/^/  got: /' "$log" >&2
  }
}

expect_absent() {
  if grep -Fq -- "$1" "$log"; then
    fail "unexpected command: $1"
    sed 's/^/  got: /' "$log" >&2
  fi
}

expect_stdout() {
  if ! printf '%s\n' "$1" | grep -Fq -- "$2"; then
    fail "expected output: $2"
    printf '%s\n' "$1" | sed 's/^/  got: /' >&2
  fi
}

dash -n "$helper" || fail "kaadzos-control does not parse as POSIX sh"
[ -f "$gui_file" ] || fail "the settings window is missing"

run audio-mute
expect 'wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle'

run mic-mute
expect 'wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle'

run volume-up
expect 'wpctl set-volume -l 1.5 @DEFAULT_AUDIO_SINK@ 5%+'

run volume-down
expect 'wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-'

# The volume and brightness sliders call the exact-percentage actions.
run volume-set 35
expect 'wpctl set-volume @DEFAULT_AUDIO_SINK@ 35%'
run_fails volume-set loud
expect_absent 'wpctl set-volume'

run brightness-set 45
expect 'brightnessctl set 45%'
run brightness-up
expect 'brightnessctl set 5%+'
run brightness-down
expect 'brightnessctl set 5%-'

# Wi-Fi, status and the advanced editor are one click from the window.
run wifi
expect 'kaadzos-network connect'

run network-status
expect 'kaadzos-network status'

run network-advanced
expect 'kaadzos-network advanced'

run bluetooth-toggle
expect 'kaadzos-bluetooth toggle'

# The power profile radio list and the two Waybar entry points.
run power-profile-set performance
expect 'powerprofilesctl set performance'
run_fails power-profile-set turbo
expect_absent 'powerprofilesctl set'

run power-profile
expect 'kaadzos-gui control --page power'

run power
expect 'kaadzos-gui control --page power'

# Restart and shutdown ask first; the window passes --force after its own
# dialog, so a binding or a script still gets exactly one question.
FAKE_CONFIRM=1
export FAKE_CONFIRM
run reboot
expect 'kaadzos-gui --confirm Restart the computer?'
expect_absent 'systemctl reboot'

FAKE_CONFIRM=0
export FAKE_CONFIRM
run reboot
expect 'systemctl reboot'

run reboot --force
expect 'systemctl reboot'

FAKE_CONFIRM=1
export FAKE_CONFIRM
run poweroff
expect_absent 'systemctl poweroff'

FAKE_CONFIRM=0
export FAKE_CONFIRM
run poweroff
expect 'systemctl poweroff'

run sound-mixer
# The mixer is started in the background, so wait for its fake to write.
wait_for 'pavucontrol '

run accent-set blue
expect 'kaadzos-accent blue'

run printers
expect 'kaadzos-settings printers'

run hardware
expect 'kaadzos-settings hardware'

# Every page opens in the one window.
run menu
expect 'kaadzos-gui control --page network'
run sound
expect 'kaadzos-gui control --page sound'
run brightness
expect 'kaadzos-gui control --page display'
run bluetooth
expect 'kaadzos-gui control --page bluetooth'
run volume
expect 'kaadzos-gui control --page sound'

# The state probe feeds the switches and sliders.
FAKE_POWER_PROFILE=performance
export FAKE_POWER_PROFILE
out=$("$helper" status 2>/dev/null || true)
for line in 'volume=' 'muted=' 'mic_muted=' 'brightness=' 'night=' \
            'network=' 'bluetooth=' 'accent=' 'battery=Battery 80%' \
            'profile=performance'; do
  expect_stdout "$out" "$line"
done

# No optional command and no window: nothing runs, nothing fails.
saved_path=$PATH
for stub in "$bin"/*; do
  rm -f "$stub"
done
PATH="$bin"
export PATH
: > "$log"
run audio-mute
run sound-mixer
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
