#!/bin/sh
# Checks for the GTK 3 Settings and Control Centre window.
#
# The page table, the state parser, the settings reader and the stylesheet are
# plain Python, so they are checked without a display. When python3-gi, GTK 3
# and Xvfb are in the container, the test also builds every page in a real GTK
# session, which catches a widget that no longer exists.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
gui="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-gui.py"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

[ -r "$gui" ] || fail "kaadzos-gui.py is missing"

python3 - "$gui" <<'PY' || fail "kaadzos-gui.py does not parse as Python"
import ast, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    ast.parse(handle.read(), sys.argv[1])
PY

export XDG_CONFIG_HOME="$tmp/config"
export XDG_CACHE_HOME="$tmp/cache"
mkdir -p "$XDG_CONFIG_HOME/kaadzos"
printf 'accent=blue\n' > "$XDG_CONFIG_HOME/kaadzos/theme.conf"
printf 'keyboard_layout=de\ntouchpad_tap=off\n' \
  > "$XDG_CONFIG_HOME/kaadzos/settings.conf"
mkdir -p "$XDG_CACHE_HOME/kaadzos"
printf 'status=update-available\nlatest_version=0.5.8\nupgrade_count=2\n' \
  > "$XDG_CACHE_HOME/kaadzos/update-state"

echo "== both page tables are complete =="
python3 "$gui" settings --list > "$tmp/settings.txt" \
  || fail "the settings page table is invalid"
python3 "$gui" control --list > "$tmp/control.txt" \
  || fail "the control page table is invalid"

for page in appearance input display network printers hardware bluetooth \
            sound power packages updates opencode defaults about; do
  grep -Fq -- "page	$page" "$tmp/settings.txt" \
    || fail "the settings table is missing the $page page"
done
for page in network sound display bluetooth accent power printers updates session; do
  grep -Fq -- "page	$page" "$tmp/control.txt" \
    || fail "the control table is missing the $page page"
done

# Every row points at a command the image ships; the module refuses to start
# otherwise, so a successful --list already proves it.
echo "== the helpers keep the work =="
for needle in \
  "row	appearance	wallpaper-grid	Wallpapers" \
  "row	appearance	wallpaper	Wallpaper" \
  "row	appearance	switch	Night light	kaadzos-control night-light" \
  "row	appearance	switch	Desktop clock" \
  "row	input	switch	Touchpad tap" \
  "row	hardware	show	System information	kaadzos-settings system-info" \
  "row	printers	action	Printers: manage	kaadzos-settings printer-manager" \
  "row	updates	value	KaadzOS version" \
  "row	updates	update	Check for updates	kaadzos-update check" \
  "row	updates	update	Install updates	kaadzos-update install" \
  "row	updates	update-status	Status"; do
  grep -Fq -- "$needle" "$tmp/settings.txt" \
    || fail "the settings table is missing: $needle"
done
for needle in \
  "row	sound	slider	Output volume	kaadzos-control volume-set" \
  "row	display	slider	Brightness	kaadzos-control brightness-set" \
  "row	power	choice	Power profile	kaadzos-control power-profile-set" \
  "row	session	confirm	Restart	kaadzos-control reboot --force"; do
  grep -Fq -- "$needle" "$tmp/control.txt" \
    || fail "the control table is missing: $needle"
done

echo "== the accent and the state come from the user's files =="
python3 - "$gui" <<'PY' || fail "the accent, state or settings helpers are wrong"
import importlib.util
import sys

spec = importlib.util.spec_from_file_location("kaadzos_gui", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

if module.accent_name() != "blue":
    raise SystemExit("theme.conf accent was not read: %r" % module.accent_name())
if module.accent_hex() != "#3b82f6":
    raise SystemExit("the blue accent hex is wrong: %r" % module.accent_hex())
if module.accent_hex("/nonexistent/theme.conf") != "#ffffff":
    raise SystemExit("the default accent must be white")

state = module.parse_state("volume=35\nmuted=on\nnetwork=Connected to eth0\n")
if state.get("volume") != "35" or state.get("network") != "Connected to eth0":
    raise SystemExit("parse_state lost a value: %r" % state)

settings = module.read_settings()
if settings.get("keyboard_layout") != "de" or settings.get("touchpad_tap") != "off":
    raise SystemExit("settings.conf was not read: %r" % settings)

sheet = module.css("#22c55e")
for needle in ("#22c55e", "Inter Tight", "switch:checked", "scale highlight",
               "row:selected", "wallpaper-tile", "wallpaper-name"):
    if needle not in sheet:
        raise SystemExit("the stylesheet is missing %r" % needle)
if module.check_commands("settings") or module.check_commands("control"):
    raise SystemExit("a row runs a command the image does not ship")
if len(module.WALLPAPERS) != 7:
    raise SystemExit("the wallpaper grid must list seven images")
if module.DEFAULT_WALLPAPER != "04-fuji.png":
    raise SystemExit("the default wallpaper is wrong: %r" % module.DEFAULT_WALLPAPER)
if module.WALLPAPER_DIR != "/usr/share/backgrounds/kaadzos/wallpapers":
    raise SystemExit("the wallpaper folder changed: %r" % module.WALLPAPER_DIR)
if not module.MARK_PATH.endswith("/kaadzos-mark.png"):
    raise SystemExit("the About mark path is wrong: %r" % module.MARK_PATH)

update = module.read_update_state()
if update.get("status") != "update-available":
    raise SystemExit("the update state was not read: %r" % update)
if update.get("latest_version") != "0.5.8":
    raise SystemExit("the update version was lost: %r" % update)
PY

echo "== the window builds every page =="
if python3 -c 'import gi' 2>/dev/null && command -v xvfb-run >/dev/null 2>&1; then
  for app in settings control; do
    xvfb-run -a python3 "$gui" "$app" --self-test \
      || fail "the $app window could not build its pages"
  done
else
  echo "notice: python3-gi or xvfb-run is absent; page construction skipped"
fi

echo "gui test passed"
