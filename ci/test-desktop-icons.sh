#!/bin/sh
# Functional checks for the desktop shortcut icons without a Wayland session.
# The Python client keeps its GTK import inside main(), so the accent, shortcut
# and CSS helpers can be exercised here. The wrapper must refuse a missing
# dependency instead of failing in the Sway config.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
py="$root/config/includes.chroot/usr/local/libexec/kaadzos/desktop-icons.py"
wrapper="$root/config/includes.chroot/usr/local/bin/kaadzos-desktop-app"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
mkdir -p "$bin" "$tmp/home/.config/kaadzos"
: > "$tmp/python.log"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

[ -r "$py" ] || fail "desktop-icons.py is missing"
[ -x "$wrapper" ] || fail "kaadzos-desktop-app is not executable"
dash -n "$wrapper" || fail "kaadzos-desktop-app does not parse as POSIX sh"

# Import the module without GTK, in a fresh config home whose accent is blue.
printf 'accent=blue\n' > "$tmp/home/.config/kaadzos/theme.conf"
XDG_CONFIG_HOME="$tmp/home/.config" python3 - "$py" <<'PY' || fail "the Python helpers are wrong"
import importlib.util
import sys

spec = importlib.util.spec_from_file_location("kaadzos_icons", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

assert module.accent_hex() == "#3b82f6", module.accent_hex()
assert module.accent_hex("/nonexistent/theme.conf") == "#ffffff"
assert "color: #22c55e" in module.css("#22c55e")
assert module.css("bogus") == module.css("#ffffff")
commands = [entry[2] for entry in module.SHORTCUTS]
assert commands == [("foot",), ("thunar",), ("epiphany",)], commands
# The clock is centered and has three hands; no numbers are drawn.
hours = module.clock_angles(module.datetime.datetime(2026, 12, 27, 3, 0))
assert abs(hours[0] - module.math.pi / 2) < 1e-9, hours
assert abs(hours[1]) < 1e-9, hours
assert module.CLOCK_DIAMETER >= 200
print("helpers ok")
PY

# The desktop clock setting: a missing key means on, and only off hides it.
XDG_CONFIG_HOME="$tmp/home/.config" python3 - "$py" <<'PY' \
  || fail "the desktop clock setting is wrong"
import importlib.util
import os
import sys

spec = importlib.util.spec_from_file_location("kaadzos_icons", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

path = os.path.join(module.config_home(), "kaadzos", "settings.conf")
assert module.desktop_clock_enabled() is True, "a missing key must mean on"
with open(path, "w", encoding="utf-8") as handle:
    handle.write("accent=blue\ndesktop_clock=off\n")
assert module.desktop_clock_enabled() is False, "off must hide the clock"
with open(path, "w", encoding="utf-8") as handle:
    handle.write("desktop_clock=on\n")
assert module.desktop_clock_enabled() is True, "on must show the clock"
print("clock setting ok")
PY

# An unknown accent name must fall back to white.
printf 'accent=purple\n' > "$tmp/home/.config/kaadzos/theme.conf"
XDG_CONFIG_HOME="$tmp/home/.config" python3 - "$py" <<'PY' || fail "an unknown accent must fall back to white"
import importlib.util
import sys

spec = importlib.util.spec_from_file_location("kaadzos_icons", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
assert module.accent_hex() == "#ffffff", module.accent_hex()
PY

if python3 -c 'import cairo' 2>/dev/null; then
  XDG_CONFIG_HOME="$tmp/home/.config" python3 "$py" --self-test \
    || fail "the clock drawing self-test failed"
else
  echo "notice: cairo is absent; the clock drawing self-test skipped"
fi

# The client must not reserve space or draw above a window.
if grep -Fq 'auto_exclusive_zone' "$py"; then
  fail "the icons must not claim an exclusive zone"
fi
if grep -Fq 'GtkLayerShell.Layer.TOP' "$py"; then
  fail "the icons must stay on the bottom layer"
fi
grep -Fq 'KeyboardMode.NONE' "$py" \
  || fail "the icons must not take the keyboard"
grep -Fq 'cairo.Region(cairo.RectangleInt(0, 0, 0, 0))' "$py" \
  || fail "the clock must set an empty input region"
grep -Fq 'get_window()' "$py" \
  || fail "the clock must set the input region on its Wayland surface"
grep -Fq 'size-allocate' "$py" \
  || fail "the clock must reapply its input region after a resize"
grep -Fq 'button-press-event' "$py" \
  || fail "the clock must open the app menu when a click reaches it"
grep -Fq 'launch(("kaadzos-desktop", "menu"))' "$py" \
  || fail "the clock must start kaadzos-desktop menu"
grep -Fq 'desktop_clock_enabled' "$py" \
  || fail "the clock must follow the desktop clock setting"
grep -Fq 'strftime("%a %d %b")' "$py" \
  || fail "the clock date must be the lowercase day-month form"
grep -Fq 'kaadzos/desktop-icons\.py' "$wrapper" \
  || fail "the wrapper does not manage the icons process"
if grep -Fq "pgrep -f 'kaadzos/desktop-icons" "$wrapper"; then
  fail "the wrapper must anchor the process match to the client"
fi

# A missing client file must fail clearly, not start half a client.
if KAADZOS_DESKTOP_APP="$tmp/missing.py" "$wrapper" start >/dev/null 2>&1; then
  fail "start must fail when the client file is missing"
fi

# An unknown action is refused.
if "$wrapper" nonsense >/dev/null 2>&1; then
  fail "an unknown action must be refused"
fi

# Fake python3: the -c dependency probe succeeds, and a launch is recorded.
cat > "$bin/python3" <<'EOF'
#!/bin/sh
if [ "${1:-}" = -c ]; then
  exit 0
fi
{
  printf 'python3'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
EOF
chmod +x "$bin/python3"

client="$tmp/client.py"
printf '# fake client\n' > "$client"

# Without a Wayland display the wrapper reports and exits cleanly.
if ! message=$(PATH="$bin:$PATH" KAADZOS_DESKTOP_APP="$client" WAYLAND_DISPLAY= \
    "$wrapper" start 2>&1); then
  fail "start without a Wayland display must exit 0"
fi
printf '%s\n' "$message" | grep -Fq 'no Wayland display' \
  || fail "start without a Wayland display must say why"

# With a display the wrapper launches the client in the background.
PATH="$bin:$PATH" KAADZOS_DESKTOP_APP="$client" WAYLAND_DISPLAY=wayland-test \
  KAADZOS_TEST_LOG="$tmp/python.log" "$wrapper" start >/dev/null 2>&1 \
  || fail "start with a Wayland display failed"
tries=0
while [ "$tries" -lt 20 ] && ! grep -Fq -- "$client" "$tmp/python.log"; do
  tries=$((tries + 1))
  sleep 0.1
done
grep -Fq -- "[$client]" "$tmp/python.log" \
  || {
    fail "start did not launch the client in the background"
    sed 's/^/  got: /' "$tmp/python.log" >&2
  }

"$wrapper" stop >/dev/null 2>&1 || fail "stop exited nonzero"

[ "$failed" -eq 0 ] || exit 1
echo "desktop shortcut icons are valid"
