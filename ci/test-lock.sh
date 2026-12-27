#!/bin/sh
# Checks for the lock-screen wrapper and its dimmed-wallpaper helper. No
# display, GTK or image work is needed: the parser, fallbacks and the argument
# passed to swaylock are tested with a fake swaylock.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
wrapper="$root/config/includes.chroot/usr/local/bin/kaadzos-lock"
py="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-lock-image.py"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
home="$tmp/home"
cache="$tmp/cache"
mkdir -p "$bin" "$home/.config/kaadzos" "$home/.config/sway/config.d" "$cache"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

[ -x "$wrapper" ] || fail "kaadzos-lock is not executable"
[ -r "$py" ] || fail "kaadzos-lock-image.py is missing"
dash -n "$wrapper" || fail "kaadzos-lock does not parse as POSIX sh"
python3 - "$py" <<'PY' || fail "kaadzos-lock-image.py does not parse as Python"
import ast, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    ast.parse(handle.read(), sys.argv[1])
PY

wall="$tmp/wall paper.png"
printf 'png\n' > "$wall"
printf 'output * bg "%s" fill\n' "$wall" \
  > "$home/.config/sway/config.d/10-wallpaper.conf"

XDG_CONFIG_HOME="$home/.config" python3 - "$py" <<'PY' || fail "the wallpaper parser is wrong"
import importlib.util
import sys
import os

spec = importlib.util.spec_from_file_location("kaadzos_lock", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
home = os.environ["XDG_CONFIG_HOME"]
expected = os.path.join(os.path.dirname(os.path.dirname(home)),
                        "wall paper.png")
assert module.current_wallpaper(home) == expected, module.current_wallpaper(home)
PY

printf 'wallpaper=%s\n' "$wall" > "$home/.config/kaadzos/settings.conf"
rm -rf "$home/.config/sway"
XDG_CONFIG_HOME="$home/.config" python3 - "$py" <<'PY' || fail "the settings fallback is wrong"
import importlib.util
import sys
import os

spec = importlib.util.spec_from_file_location("kaadzos_lock", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)
home = os.environ["XDG_CONFIG_HOME"]
expected = os.path.join(os.path.dirname(os.path.dirname(home)),
                        "wall paper.png")
assert module.current_wallpaper(home) == expected
PY

# A fake swaylock records the arguments. The cached image is used when present.
cat > "$bin/swaylock" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" > "$KAADZOS_TEST_LOG"
EOF
chmod +x "$bin/swaylock"
mkdir -p "$cache/kaadzos"
printf 'dim\n' > "$cache/kaadzos/lock-wallpaper.png"

: > "$tmp/log"
PATH="$bin:$PATH" HOME="$tmp/home" XDG_CACHE_HOME="$cache" \
  KAADZOS_TEST_LOG="$tmp/log" "$wrapper" lock >/dev/null 2>&1 \
  || fail "kaadzos-lock lock exited nonzero"
grep -qx -- '-f' "$tmp/log" || fail "swaylock did not get -f"
grep -qx -- '-i' "$tmp/log" || fail "swaylock did not get -i"
grep -qx "$cache/kaadzos/lock-wallpaper.png" "$tmp/log" \
  || fail "swaylock did not use the dimmed cache"

# Without a cache the wrapper still locks, with the normal config only.
rm -f "$cache/kaadzos/lock-wallpaper.png"
: > "$tmp/log"
PATH="$bin:$PATH" HOME="$tmp/home" XDG_CACHE_HOME="$cache" \
  KAADZOS_TEST_LOG="$tmp/log" "$wrapper" lock >/dev/null 2>&1 \
  || fail "kaadzos-lock without a cache exited nonzero"
if grep -qx -- '-i' "$tmp/log"; then
  fail "a missing cache must not add an image argument"
fi

if "$wrapper" nonsense >/dev/null 2>&1; then
  fail "an unknown action must be refused"
fi

[ "$failed" -eq 0 ] || exit 1
echo "lock screen wrapper and wallpaper parser are valid"
