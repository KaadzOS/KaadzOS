#!/bin/sh
# Functional checks for kaadzos-desktop without a Wayland session. A fake
# swaymsg serves two Sway trees in order: an empty workspace, then a focused
# window. The watcher must install the pointer binding for the first and remove
# it for the second, so a --whole-window click can never fire over a window.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-desktop"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
trees="$tmp/trees"
log="$tmp/commands.log"
state="$tmp/calls"
mkdir -p "$bin" "$trees"
: > "$state"

export HOME="$tmp/home"
export PATH="$bin:$PATH"
export KAADZOS_TEST_LOG="$log"
export KAADZOS_TEST_DIR="$trees"
export KAADZOS_TEST_STATE="$state"
mkdir -p "$HOME"

# Sway's pretty JSON puts "focused" before "type" in a node, so the fixtures
# keep that order.
cat > "$trees/tree.1.json" <<'EOF'
{
  "id": 1,
  "type": "root",
  "focused": false,
  "nodes": [
    {
      "id": 2,
      "type": "output",
      "focused": false,
      "nodes": [
        {
          "id": 3,
          "name": "1",
          "focused": true,
          "nodes": [
          ],
          "floating_nodes": [
          ],
          "type": "workspace"
        }
      ]
    }
  ]
}
EOF

cat > "$trees/tree.2.json" <<'EOF'
{
  "id": 1,
  "type": "root",
  "focused": false,
  "nodes": [
    {
      "id": 2,
      "type": "output",
      "focused": false,
      "nodes": [
        {
          "id": 3,
          "name": "1",
          "focused": false,
          "nodes": [
            {
              "id": 4,
              "app_id": "foot",
              "focused": true,
              "nodes": [
              ],
              "floating_nodes": [
              ],
              "type": "con"
            }
          ],
          "type": "workspace"
        }
      ]
    }
  ]
}
EOF

cat > "$bin/swaymsg" <<'EOF'
#!/bin/sh
{
  printf 'swaymsg'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
if [ "${1:-}" = -t ] && [ "${2:-}" = get_version ]; then
  printf '{"human_readable":"1.10"}\n'
  exit 0
fi
if [ "${1:-}" = -t ] && [ "${2:-}" = get_tree ]; then
  calls=$(cat "$KAADZOS_TEST_STATE" 2>/dev/null || printf '0')
  calls=$((calls + 1))
  printf '%s\n' "$calls" > "$KAADZOS_TEST_STATE"
  if [ -f "$KAADZOS_TEST_DIR/tree.$calls.json" ]; then
    cat "$KAADZOS_TEST_DIR/tree.$calls.json"
  else
    cat "$KAADZOS_TEST_DIR/tree.$((calls - 1)).json"
  fi
  exit 0
fi
exit 0
EOF
chmod +x "$bin/swaymsg"

cat > "$bin/fuzzel" <<'EOF'
#!/bin/sh
{
  printf 'fuzzel'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
EOF
chmod +x "$bin/fuzzel"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

dash -n "$helper" || fail "kaadzos-desktop does not parse as POSIX sh"

bind='swaymsg [bindsym --whole-window button1 exec kaadzos-desktop menu]'
unbind='swaymsg [unbindsym --whole-window button1]'

: > "$log"
: > "$state"
KAADZOS_DESKTOP_MAX_POLLS=2 KAADZOS_DESKTOP_SLEEP=0 \
  "$helper" watch >/dev/null 2>&1 || fail "kaadzos-desktop watch exited nonzero"

bind_line=$(grep -n -F -- "$bind" "$log" | head -n 1 | cut -d: -f1)
unbind_line=$(grep -n -F -- "$unbind" "$log" | head -n 1 | cut -d: -f1)
[ -n "$bind_line" ] || {
  fail "the binding was not installed on an empty workspace"
  sed 's/^/  got: /' "$log" >&2
}
[ -n "$unbind_line" ] || {
  fail "the binding was not removed when a window took focus"
  sed 's/^/  got: /' "$log" >&2
}
if [ -n "$bind_line" ] && [ -n "$unbind_line" ] && [ "$bind_line" -ge "$unbind_line" ]; then
  fail "the binding must be installed before it is removed"
fi
if [ "$(grep -c -F -- "$bind" "$log")" -ne 1 ]; then
  fail "the empty workspace must install the binding exactly once"
fi

# A workspace that already holds a window never gets the binding.
: > "$log"
: > "$state"
cp "$trees/tree.2.json" "$trees/tree.1.json.bak"
mv "$trees/tree.1.json" "$trees/tree.empty.json"
mv "$trees/tree.2.json" "$trees/tree.1.json"
KAADZOS_DESKTOP_MAX_POLLS=2 KAADZOS_DESKTOP_SLEEP=0 \
  "$helper" watch >/dev/null 2>&1 || fail "the second watch run exited nonzero"
if grep -Fq -- "$bind" "$log"; then
  fail "a workspace with a focused window must not get the binding"
fi
mv "$trees/tree.1.json" "$trees/tree.2.json"
mv "$trees/tree.empty.json" "$trees/tree.1.json"
rm -f "$trees/tree.1.json.bak"

# The menu entry point is the plain fuzzel launcher, not dmenu mode.
: > "$log"
"$helper" menu >/dev/null 2>&1 || fail "kaadzos-desktop menu exited nonzero"
grep -Fqx 'fuzzel' "$log" || {
  fail "the desktop menu must start fuzzel"
  sed 's/^/  got: /' "$log" >&2
}
if grep -Fq -- '--dmenu' "$log"; then
  fail "the desktop menu must open the app launcher, not dmenu mode"
fi

if "$helper" nonsense >/dev/null 2>&1; then
  fail "an unknown action must be refused"
fi

[ "$failed" -eq 0 ] || exit 1
echo "desktop click actions are valid"
