#!/bin/sh
# Functional checks for kaadzos-clipboard without a Wayland session. wl-paste,
# wl-copy, fuzzel and notify-send are fakes first in PATH, so the history file,
# the 50-clip cap, the duplicate drop and the pick path are all exercised.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-clipboard"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
home="$tmp/home"
cache="$tmp/cache"
mkdir -p "$bin" "$home" "$cache"

export HOME="$home"
export XDG_CACHE_HOME="$cache"
export PATH="$bin:$PATH"
export FAKE_CLIP_CHOICE=""
export FAKE_CLIP_OUT="$tmp/copied"
history="$cache/kaadzos/clipboard.history"

cat > "$bin/wl-copy" <<'EOF'
#!/bin/sh
cat > "$FAKE_CLIP_OUT"
EOF

cat > "$bin/fuzzel" <<'EOF'
#!/bin/sh
cat > "$KAADZOS_FUZZEL_INPUT" 2>/dev/null || true
printf '%s\n' "$FAKE_CLIP_CHOICE"
EOF

cat > "$bin/wl-paste" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" > "$KAADZOS_PASTE_ARGS"
exit 0
EOF

cat > "$bin/notify-send" <<'EOF'
#!/bin/sh
exit 0
EOF

chmod +x "$bin/wl-copy" "$bin/fuzzel" "$bin/wl-paste" "$bin/notify-send"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

[ -x "$helper" ] || fail "kaadzos-clipboard is not executable"
dash -n "$helper" || fail "kaadzos-clipboard does not parse as POSIX sh"

# A stored clip becomes the newest record, base64-encoded.
printf 'first clip\n' | "$helper" store || fail "store exited nonzero"
[ -s "$history" ] || fail "store did not write the history file"
if [ "$(head -n 1 "$history" | base64 -d)" != 'first clip' ]; then
  fail "the stored clip is not the newest record"
fi

# A repeated clip is dropped, and an empty clip is ignored.
printf 'first clip\n' | "$helper" store || fail "a repeated store exited nonzero"
printf '' | "$helper" store || fail "an empty store exited nonzero"
if [ "$(wc -l < "$history")" -ne 1 ]; then
  fail "duplicates or empty clips were stored"
fi

# A second, different clip goes on top; a multi-line clip stays one record.
printf 'second clip\n' | "$helper" store || fail "the second store exited nonzero"
printf 'line one\nline two\n' | "$helper" store \
  || fail "a multi-line store exited nonzero"
if [ "$(wc -l < "$history")" -ne 3 ]; then
  fail "a multi-line clip was split into several records"
fi
if [ "$(sed -n 2p "$history" | base64 -d)" != 'second clip' ]; then
  fail "the history is not newest first"
fi
if [ "$(head -n 1 "$history" | base64 -d)" != 'line one
line two' ]; then
  fail "the multi-line clip was not kept whole"
fi

# Only the last 50 clips are kept.
i=0
while [ "$i" -lt 60 ]; do
  printf 'clip %s\n' "$i" | "$helper" store || fail "a bulk store exited nonzero"
  i=$((i + 1))
done
if [ "$(wc -l < "$history")" -ne 50 ]; then
  fail "the history is not capped at 50 clips"
fi
if [ "$(head -n 1 "$history" | base64 -d)" != 'clip 59' ]; then
  fail "the newest clip is not at the top after the cap"
fi

# The picker lists the clips one line each, plus the clear entry, and copies
# the chosen clip back. Start again from two known clips: the 50-clip cap
# above already pushed the multi-line clip out of the history.
"$helper" clear || fail "clear before the pick test exited nonzero"
printf 'line one\nline two\n' | "$helper" store \
  || fail "the multi-line store before the pick failed"
printf 'second clip\n' | "$helper" store \
  || fail "the second store before the pick failed"
export KAADZOS_FUZZEL_INPUT="$tmp/fuzzel-input"
FAKE_CLIP_CHOICE='line one line two'
"$helper" pick || fail "pick exited nonzero"
if [ "$(cat "$FAKE_CLIP_OUT")" != 'line one
line two' ]; then
  fail "pick did not copy the chosen clip back"
fi
grep -Fq 'line one line two' "$KAADZOS_FUZZEL_INPUT" \
  || fail "the list must show each clip on one line"
grep -Fqx 'Clear clipboard history' "$KAADZOS_FUZZEL_INPUT" \
  || fail "the list must offer to clear the history"
if [ "$(wc -l < "$KAADZOS_FUZZEL_INPUT")" -ne 3 ]; then
  fail "the list must hold both clips and the clear entry"
fi

# Choosing the clear entry empties the history.
FAKE_CLIP_CHOICE='Clear clipboard history'
"$helper" pick || fail "the clear entry exited nonzero"
[ ! -e "$history" ] || fail "the clear entry did not remove the history"

# The clear subcommand works on its own, and an empty history is not an error.
printf 'again\n' | "$helper" store || fail "store after clear exited nonzero"
"$helper" clear || fail "clear exited nonzero"
[ ! -e "$history" ] || fail "clear did not remove the history"
rm -f "$FAKE_CLIP_OUT"
KAADZOS_FUZZEL_INPUT="$tmp/empty-input"
export KAADZOS_FUZZEL_INPUT
rm -f "$KAADZOS_FUZZEL_INPUT"
"$helper" pick || fail "pick on an empty history must exit 0"
[ ! -s "$FAKE_CLIP_OUT" ] || fail "pick on an empty history must not copy"

# A cancelled picker copies nothing.
printf 'kept\n' | "$helper" store || fail "store before cancel exited nonzero"
FAKE_CLIP_CHOICE=''
"$helper" pick || fail "a cancelled pick must exit 0"
[ ! -s "$FAKE_CLIP_OUT" ] || fail "a cancelled pick must not copy"

# The watcher asks wl-paste for text only and passes itself for the store.
export KAADZOS_PASTE_ARGS="$tmp/paste-args"
"$helper" watch || fail "watch exited nonzero"
grep -Fq -- '--type text' "$KAADZOS_PASTE_ARGS" \
  || fail "the watcher must ask wl-paste for text"
grep -Fq -- '--watch' "$KAADZOS_PASTE_ARGS" \
  || fail "the watcher must use wl-paste --watch"
grep -Fq -- "$helper store" "$KAADZOS_PASTE_ARGS" \
  || fail "the watcher must store each clip through itself"

# Missing wl-clipboard is a clean exit, not a session error.
mkdir -p "$tmp/emptybin"
env PATH="$tmp/emptybin" "$helper" watch >/dev/null 2>&1 \
  || fail "watch without wl-clipboard must exit 0"

if "$helper" nonsense >/dev/null 2>&1; then
  fail "an unknown action must be refused"
fi

[ "$failed" -eq 0 ] || exit 1
echo "clipboard history is valid"
