#!/bin/sh
# Checks for the volume/brightness popup. The GTK window is not built here;
# the parser, the wrapper validation and the FIFO hand-off are tested without
# a display. The fake python3 stands in for the long-lived window.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
wrapper="$root/config/includes.chroot/usr/local/bin/kaadzos-osd"
py="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-osd.py"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
runtime="$tmp/run"
mkdir -p "$bin" "$runtime"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

[ -x "$wrapper" ] || fail "kaadzos-osd is not executable"
[ -r "$py" ] || fail "kaadzos-osd.py is missing"
dash -n "$wrapper" || fail "kaadzos-osd does not parse as POSIX sh"
python3 - "$py" <<'PY' || fail "kaadzos-osd.py does not parse as Python"
import ast, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    ast.parse(handle.read(), sys.argv[1])
PY

python3 - "$py" <<'PY' || fail "the OSD parser is wrong"
import importlib.util
import sys

spec = importlib.util.spec_from_file_location("kaadzos_osd", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

assert module.parse_command("volume 35\n") == ("volume", 35)
assert module.parse_command("brightness 0") == ("brightness", 0)
assert module.parse_command("brightness 100") == ("brightness", 100)
for bad in ("", "volume", "volume 101", "brightness -1", "brightness loud",
            "other 30", "volume 12 extra"):
    assert module.parse_command(bad) is None, bad
assert module.accent_hex("/nonexistent/theme.conf") == "#ffffff"
print("parser ok")
PY

# Bad levels are refused before anything starts.
if "$wrapper" volume 101 >/dev/null 2>&1; then
  fail "volume 101 must be refused"
fi
if "$wrapper" other 20 >/dev/null 2>&1; then
  fail "an unknown kind must be refused"
fi

# No Wayland display: a clean no-op.
PATH="$bin:$PATH" WAYLAND_DISPLAY= "$wrapper" volume 35 >/dev/null 2>&1 \
  || fail "the OSD must exit 0 without a display"

# A fake window creates the ready file and FIFO, then records the line.
cat > "$bin/python3" <<'EOF'
#!/bin/sh
runtime=${XDG_RUNTIME_DIR:?}
mkdir -p "$runtime"
mkfifo "$runtime/kaadzos-osd.fifo"
printf '1\n' > "$runtime/kaadzos-osd.ready"
printf '%s\n' "$$" > "$runtime/kaadzos-osd.pid"
# Read one line and record it, so the wrapper's bounded write completes.
IFS= read -r line < "$runtime/kaadzos-osd.fifo" || true
printf '%s\n' "$line" > "$KAADZOS_TEST_LOG"
exit 0
EOF
chmod +x "$bin/python3"

: > "$tmp/log"
PATH="$bin:$PATH" XDG_RUNTIME_DIR="$runtime" WAYLAND_DISPLAY=wayland-test \
  KAADZOS_OSD_GUI="$py" KAADZOS_TEST_LOG="$tmp/log" \
  "$wrapper" volume 42 >/dev/null 2>&1 \
  || fail "the OSD wrapper failed to write a level"
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ -s "$tmp/log" ] && break
  sleep 0.1
done
grep -qx 'volume 42' "$tmp/log" || fail "the OSD did not receive volume 42"

[ "$failed" -eq 0 ] || exit 1
echo "volume and brightness popup is valid"
