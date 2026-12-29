#!/bin/sh
# Functional checks for kaadzos-settings without touching the host session.
# Every external command is a fake first in PATH, and XDG_CONFIG_HOME points
# at a throwaway tree so overrides and settings.conf stay under the test. The
# window is stubbed through KAADZOS_GUI, so these checks cover the actions
# behind every row.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-settings"
file_action="$root/config/includes.chroot/usr/local/bin/kaadzos-file-action"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
home="$tmp/home"
config="$tmp/config"
log="$tmp/commands.log"
mkdir -p "$bin" "$home" "$config"

export HOME="$home"
export XDG_CONFIG_HOME="$config"
export PATH="$bin:$PATH"
export KAADZOS_TEST_LOG="$log"
export KAADZOS_FILE_ACTION="$file_action"
export KAADZOS_OS_RELEASE="$tmp/os-release"
export KAADZOS_GUI="$bin/kaadzos-gui"
export KAADZOS_PYTHON="$(command -v python3)"

cat > "$tmp/os-release" <<'EOF'
PRETTY_NAME="KaadzOS 0.4 test"
EOF

write_logger() {
  name=$1
  cat > "$bin/$name" <<EOF
#!/bin/sh
{
  printf '%s' '$name'
  for arg in "\$@"; do printf ' [%s]' "\$arg"; done
  printf '\n'
} >> "\$KAADZOS_TEST_LOG"
EOF
  chmod +x "$bin/$name"
}

for command in gsettings xdg-settings xdg-mime swaymsg notify-send \
               kaadzos-control kaadzos-network kaadzos-packages \
               kaadzos-bluetooth opencode kaadzos-opencode kaadzos-accent nmcli \
               pavucontrol wlr-randr system-config-printer lpstat simple-scan \
               scanimage gnome-firmware fwupdmgr gnome-disks gparted \
               gparted-pkexec gsmartcontrol sensors inxi; do
  write_logger "$command"
done

cat > "$bin/gsettings" <<'EOF'
#!/bin/sh
{
  printf 'gsettings'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
if [ "${1:-}" = get ]; then
  printf "%s\n" "${FAKE_GSETTINGS_GET:-'Inter Tight 11'}"
fi
EOF
chmod +x "$bin/gsettings"

# The settings window, stubbed: it records the page it was asked to open.
cat > "$bin/kaadzos-gui" <<'EOF'
#!/bin/sh
{
  printf 'kaadzos-gui'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
exit 0
EOF
chmod +x "$bin/kaadzos-gui"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

run() {
  : > "$log"
  "$helper" "$@" >/dev/null 2>&1 || fail "kaadzos-settings $* exited nonzero"
}

expect() {
  grep -Fq -- "$1" "$log" || {
    fail "expected command: $1"
    sed 's/^/  got: /' "$log" >&2
  }
}

expect_window() {
  expect "kaadzos-gui [settings] [--page] [$1]"
}

dash -n "$helper" || fail "kaadzos-settings does not parse as POSIX sh"

state="$config/kaadzos/settings.conf"
sway_dir="$config/sway/config.d"

run keyboard us
expect 'swaymsg [input] [type:keyboard] [xkb_layout] [us]'
grep -Fq 'xkb_layout "us"' "$sway_dir/20-keyboard.conf" \
  || fail "keyboard override was not written"
grep -Fq 'keyboard_layout=us' "$state" \
  || fail "keyboard setting was not persisted"

run keyboard de
if [ "$(grep -c 'xkb_layout' "$sway_dir/20-keyboard.conf")" -ne 1 ]; then
  fail "a repeated keyboard override duplicated its config.d entry"
fi
if [ "$(grep -c '^keyboard_layout=' "$state")" -ne 1 ]; then
  fail "a repeated keyboard override duplicated its persisted setting"
fi

: > "$log"
if "$helper" keyboard 'bad layout' >/dev/null 2>&1; then
  fail "an invalid keyboard layout must be rejected"
fi
if grep -Fq 'swaymsg' "$log"; then
  fail "an invalid keyboard layout still reached swaymsg"
fi

run touchpad on
expect 'swaymsg [input] [type:touchpad] [tap] [enabled]'
grep -Fq 'tap enabled' "$sway_dir/20-touchpad.conf" \
  || fail "touchpad override was not written"
grep -Fq 'touchpad_tap=on' "$state" \
  || fail "touchpad setting was not persisted"

run touchpad off
expect 'swaymsg [input] [type:touchpad] [tap] [disabled]'
grep -Fq 'tap disabled' "$sway_dir/20-touchpad.conf" \
  || fail "touchpad override was not updated"

# The desktop clock switch writes the key the icons client reads.
run desktop-clock off
grep -Fq 'desktop_clock=off' "$state" \
  || fail "the desktop clock switch was not persisted"
if [ "$(grep -c '^desktop_clock=' "$state")" -ne 1 ]; then
  fail "a repeated desktop clock setting duplicated its key"
fi
run desktop-clock on
grep -Fq 'desktop_clock=on' "$state" \
  || fail "the desktop clock switch did not turn back on"
if "$helper" desktop-clock maybe >/dev/null 2>&1; then
  fail "an invalid desktop clock value must be rejected"
fi

run dark-style
expect 'gsettings [set] [org.gnome.desktop.interface] [color-scheme] [prefer-dark]'
expect 'gsettings [set] [org.gnome.desktop.interface] [gtk-theme] [Adwaita]'

run light-style
expect 'gsettings [set] [org.gnome.desktop.interface] [color-scheme] [default]'

run font 'Inter Tight 12'
expect 'gsettings [set] [org.gnome.desktop.interface] [font-name] [Inter Tight 12]'
grep -Fq 'font=Inter Tight 12' "$state" \
  || fail "the interface font was not persisted"

run icons Adwaita
expect 'gsettings [set] [org.gnome.desktop.interface] [icon-theme] [Adwaita]'

# A row without a value opens the matching page instead of a dialog.
run font
expect_window appearance
run icons
expect_window appearance
run appearance
expect_window appearance
run input
expect_window input
run wallpaper
expect_window appearance
run menu
expect_window appearance
run printers
expect_window printers
run hardware
expect_window hardware

run accent blue
expect 'kaadzos-accent [blue]'

run browser
expect 'xdg-settings [set] [default-web-browser] [epiphany.desktop]'

run file-manager
expect 'xdg-mime [default] [thunar.desktop] [inode/directory]'

out=$("$helper" about 2>/dev/null || true)
case $out in
  *'KaadzOS 0.4 test'*) ;;
  *) fail "About did not read the os-release fixture: $out" ;;
esac

run packages
expect 'kaadzos-packages'

run opencode
expect 'kaadzos-opencode'

run display
expect 'wlr-randr'
write_logger wdisplays
run display
expect 'wdisplays'
write_logger nwg-displays
run display
expect 'nwg-displays'

run network
expect 'kaadzos-network'
rm -f "$bin/kaadzos-network"
run network
expect 'nmcli [device] [status]'
write_logger nm-connection-editor
run network
expect 'nm-connection-editor'

# Printers and hardware use the same probed actions the old menus did.
run printer-manager
expect 'system-config-printer'

run printer-status
expect 'lpstat [-t]'

run scanner
expect 'simple-scan'

run disks
expect 'gnome-disks'

run partitions
expect 'gparted-pkexec'

run firmware
expect 'gnome-firmware'

run smart
expect 'gsmartcontrol'

run sensors
expect 'sensors'

run system-info
expect 'inxi [-Fz]'

run bluetooth
expect 'kaadzos-bluetooth [manager]'

run sound
expect 'pavucontrol'

run power
expect 'kaadzos-control [power]'

run night-light
expect 'kaadzos-control [night-light]'

image="$tmp/wall paper.png"
printf 'png' > "$image"
run wallpaper "$image"
expect "swaymsg [output * bg \"$image\" fill]"
grep -Fq "output * bg \"$image\" fill" "$sway_dir/10-wallpaper.conf" \
  || fail "wallpaper override was not written"
grep -Fq "wallpaper=$image" "$state" \
  || fail "wallpaper setting was not persisted"

if "$helper" nonsense >/dev/null 2>&1; then
  fail "an unknown action must be rejected"
fi

[ "$failed" -eq 0 ] || exit 1
echo "settings actions are valid"
