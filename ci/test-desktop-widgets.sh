#!/bin/sh
# Checks for the desktop elements pair: the GTK layer-shell helper that draws
# the dock, the clock and the shortcuts, and the sh wrapper that starts it.
# No display is needed: the app keeps its GTK import inside main(), so the
# colour, text and CSS helpers are imported and called directly, and the
# wrapper runs against fake python3/pgrep/pkill.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
app="$root/config/includes.chroot/usr/local/libexec/kaadzos/desktop-app.py"
wrapper="$root/config/includes.chroot/usr/local/bin/kaadzos-desktop-app"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
config="$tmp/config"
log="$tmp/commands.log"
mkdir -p "$bin" "$config/kaadzos"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

[ -f "$app" ] || {
  echo "missing $app" >&2
  exit 1
}

python3 -m py_compile "$app" || fail "desktop-app.py does not compile"
dash -n "$wrapper" || fail "kaadzos-desktop-app does not parse as POSIX sh"

# Colour, text and stylesheet helpers, imported without GTK or a display.
if ! XDG_CONFIG_HOME="$config" python3 - "$app" <<'PY'
import importlib.util
import os
import sys
import time

spec = importlib.util.spec_from_file_location("desktop_app", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def check(condition, message):
    if not condition:
        print("FAIL: " + message, file=sys.stderr)
        raise SystemExit(1)


check(module.accent_hex() == "#ffffff", "the accent default must be white")

theme = os.path.join(os.environ["XDG_CONFIG_HOME"], "kaadzos", "theme.conf")
with open(theme, "w", encoding="utf-8") as handle:
    handle.write("accent=blue\naccent_hex=#3b82f6\n")
check(module.accent_hex() == "#3b82f6", "the stored accent hex must be used")

with open(theme, "w", encoding="utf-8") as handle:
    handle.write("accent=blue\naccent_hex=nonsense\n")
check(module.accent_hex() == "#ffffff", "a broken accent hex must fall back to white")

os.remove(theme)
check(module.accent_hex() == "#ffffff", "a missing theme file must fall back to white")

stamp = time.struct_time((2026, 12, 25, 14, 5, 0, 4, 359, 0))
check(module.time_text(stamp) == "14:05", "time_text must render HH:MM")
check(module.date_text(stamp) == "Fri 25 December", "date_text must render the date")

names = [item[0] for item in module.DOCK_APPS]
check(names == ["Terminal", "Files", "Browser", "Settings", "Control Centre"],
      "the dock must offer terminal, files, browser, settings and control")
commands = [item[2] for item in module.DOCK_APPS]
check(commands == [("foot",), ("thunar",), ("epiphany",),
                   ("kaadzos-settings",), ("kaadzos-control",)],
      "the dock commands must match the shipped applications")
check(module.SHORTCUT_COUNT == 3, "three desktop shortcuts are expected")

sheet = module.css("#22c55e")
for needle in ("#22c55e", "#0a0a0a", "FontAwesome", "#kaadzos-dock",
               "#kaadzos-shortcuts", "#kaadzos-clock"):
    check(needle in sheet, "the stylesheet is missing " + needle)
PY
then
  fail "the desktop element helpers do not behave"
fi

# Fake commands for the wrapper.
cat > "$bin/python3" <<'EOF'
#!/bin/sh
{
  printf 'python3'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
if [ "$1" = "-c" ]; then
  [ "${FAKE_GI:-ok}" = ok ] && exit 0
  exit 1
fi
sleep 2
EOF
chmod +x "$bin/python3"

for name in pgrep pkill; do
  cat > "$bin/$name" <<EOF
#!/bin/sh
{
  printf '$name'
  for arg in "\$@"; do printf ' [%s]' "\$arg"; done
  printf '\n'
} >> "\$KAADZOS_TEST_LOG"
exit 1
EOF
  chmod +x "$bin/$name"
done

export HOME="$tmp/home"
export XDG_CONFIG_HOME="$config"
export PATH="$bin:$PATH"
export WAYLAND_DISPLAY=wayland-test
export TMPDIR="$tmp"
# The wrapper defaults to the image path; point it at the checked-out copy.
export KAADZOS_DESKTOP_APP="$app"
export KAADZOS_TEST_LOG="$log"
mkdir -p "$HOME"

: > "$log"
"$wrapper" start || fail "start with a usable python3 exited nonzero"
sleep 1
grep -Fq "python3 [$app]" "$log" || {
  fail "start did not run the helper"
  sed 's/^/  got: /' "$log" >&2
}

: > "$log"
"$wrapper" status | grep -qx stopped || fail "status must report stopped"
grep -Fq 'pgrep' "$log" || fail "status must probe the process"

: > "$log"
"$wrapper" stop || fail "stop exited nonzero"
grep -Fq 'pkill' "$log" || fail "stop must kill the helper"

: > "$log"
"$wrapper" restart || fail "restart exited nonzero"
sleep 1
grep -Fq 'pkill' "$log" || fail "restart must stop the old process"
grep -Fq "python3 [$app]" "$log" || fail "restart must start the helper again"

: > "$log"
if "$wrapper" nonsense >/dev/null 2>&1; then
  fail "an unknown action must be refused"
fi

# A python3 without GTK 3 or gtk-layer-shell must not launch the process.
: > "$log"
if FAKE_GI=broken "$wrapper" start >/dev/null 2>&1; then
  fail "start without gtk-layer-shell must fail"
fi
if grep -Fq "python3 [$app]" "$log"; then
  fail "start launched the helper without its GTK dependency"
fi

# No Wayland display means nothing to draw, and that is not an error.
: > "$log"
WAYLAND_DISPLAY= "$wrapper" start || fail "start without a display must not fail"
if grep -Fq "python3 [$app]" "$log"; then
  fail "start launched the helper without a display"
fi

[ "$failed" -eq 0 ] || exit 1
echo "desktop elements are valid"
