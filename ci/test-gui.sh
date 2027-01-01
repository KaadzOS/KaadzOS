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
icons_py="$root/config/includes.chroot/usr/local/libexec/kaadzos/desktop-icons.py"
settings_sh="$root/config/includes.chroot/usr/local/bin/kaadzos-settings"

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
# The switch test runs the real kaadzos-settings helper through the same
# command name the page table uses, with notify-send stubbed out.
bin="$tmp/bin"
mkdir -p "$bin" "$XDG_CONFIG_HOME/kaadzos"
cat > "$bin/kaadzos-settings" <<EOF
#!/bin/sh
exec sh "$settings_sh" "\$@"
EOF
chmod +x "$bin/kaadzos-settings"
cat > "$bin/notify-send" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$bin/notify-send"
export PATH="$bin:$PATH"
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
python3 - "$gui" "$icons_py" <<'PY' || fail "the accent, state or settings helpers are wrong"
import importlib.util
import os
import subprocess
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

# Every switch row must have a reachable action: either a command, or an
# on/off pair whose commands exist in ALLOWED and actually reach the helper
# through on_switch. A row with only on/off and no command must not be a
# no-op switch.
desktop_clock_row = None
switch_rows = 0
for app in ("settings", "control"):
    for _page, _title, _subtitle, rows in module.pages(app):
        for row in rows:
            if row.get("kind") != "switch":
                continue
            switch_rows += 1
            for state in (True, False):
                argv = module.switch_command(row, state)
                if not argv:
                    raise SystemExit(
                        "switch row %r has no action for state %r"
                        % (row.get("label"), state))
                if argv[0] not in module.ALLOWED:
                    raise SystemExit(
                        "switch row %r runs unknown command %r"
                        % (row.get("label"), argv[0]))
            if row.get("on") or row.get("off"):
                if (module.switch_command(row, True) != row.get("on")
                        or module.switch_command(row, False) != row.get("off")):
                    raise SystemExit(
                        "state commands for %r do not match on/off"
                        % row.get("label"))
            # Every switch row must actually reach the runner for both states.
            seen = []
            original_run = module.run_action
            module.run_action = lambda argv, capture=False: seen.append(list(argv))
            try:
                for state in (True, False):
                    if module.run_switch(row, state) is not True:
                        raise SystemExit(
                            "switch row %r did not run for state %r"
                            % (row.get("label"), state))
            finally:
                module.run_action = original_run
            if len(seen) != 2 or seen[0][0] not in module.ALLOWED \
                    or seen[1][0] not in module.ALLOWED:
                raise SystemExit(
                    "switch row %r did not run its allowed commands"
                    % row.get("label"))
            if app == "settings" and row.get("label") == "Desktop clock":
                desktop_clock_row = row
if switch_rows < 5:
    raise SystemExit("too few switch rows: %d" % switch_rows)
if desktop_clock_row is None:
    raise SystemExit("the Desktop clock switch row is missing")
with open(sys.argv[1], encoding="utf-8") as handle:
    gui_source = handle.read()
if "run_switch(row, state)" not in gui_source:
    raise SystemExit("on_switch must run run_switch(row, state)")

# Ticking Desktop clock off writes desktop_clock=off through kaadzos-settings
# desktop-clock off, and the desktop clock client reads that key as hidden;
# on writes desktop_clock=on and shows the clock again.
off = module.switch_command(desktop_clock_row, False)
on = module.switch_command(desktop_clock_row, True)
if off != ["kaadzos-settings", "desktop-clock", "off"]:
    raise SystemExit("Desktop clock off command is wrong: %r" % (off,))
if on != ["kaadzos-settings", "desktop-clock", "on"]:
    raise SystemExit("Desktop clock on command is wrong: %r" % (on,))
settings_path = os.path.join(module.config_home(), "kaadzos", "settings.conf")
icons_spec = importlib.util.spec_from_file_location("desktop_icons", sys.argv[2])
icons = importlib.util.module_from_spec(icons_spec)
icons_spec.loader.exec_module(icons)
result = subprocess.run(off, capture_output=True, text=True)
if result.returncode != 0:
    raise SystemExit("Desktop clock off failed: %s" % result.stderr)
with open(settings_path, encoding="utf-8") as handle:
    if "desktop_clock=off\n" not in handle.read():
        raise SystemExit("the clock switch did not write desktop_clock=off")
if icons.desktop_clock_enabled() is not False:
    raise SystemExit("the desktop clock must hide after the switch goes off")
result = subprocess.run(on, capture_output=True, text=True)
if result.returncode != 0:
    raise SystemExit("Desktop clock on failed: %s" % result.stderr)
with open(settings_path, encoding="utf-8") as handle:
    if "desktop_clock=on\n" not in handle.read():
        raise SystemExit("the clock switch did not write desktop_clock=on")
if icons.desktop_clock_enabled() is not True:
    raise SystemExit("the desktop clock must show after the switch goes on")
PY

echo "== the window builds every page =="
if python3 -c 'import gi' 2>/dev/null && command -v xvfb-run >/dev/null 2>&1; then
  for app in settings control; do
    XDG_CONFIG_HOME="$tmp/config" xvfb-run -a python3 "$gui" "$app" --self-test \
      || fail "the $app window could not build its pages"
  done
else
  echo "notice: python3-gi or xvfb-run is absent; page construction skipped"
fi

echo "gui test passed"
