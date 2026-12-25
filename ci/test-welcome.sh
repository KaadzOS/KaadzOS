#!/bin/sh
# Functional checks for kaadzos-welcome. The live session must stay quiet, an
# installed system must show the window exactly once, the seen marker must be
# written before the window opens, and the text must name the shortcuts.
# zenity is a fake first in PATH; the installed marker is a throwaway file.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-welcome"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
empty="$tmp/empty"
home="$tmp/home"
config="$tmp/config"
log="$tmp/zenity.log"
mkdir -p "$bin" "$empty" "$home" "$config"

export HOME="$home"
export XDG_CONFIG_HOME="$config"
export KAADZOS_TEST_LOG="$log"
export KAADZOS_INSTALLED_MARKER="$tmp/installed"
seen="$config/kaadzos/welcome-seen.conf"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

cat > "$bin/zenity" <<'EOF'
#!/bin/sh
{
  printf 'zenity'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
exit 0
EOF
chmod +x "$bin/zenity"

dash -n "$helper" || fail "kaadzos-welcome does not parse as POSIX sh"

# Live session: no installed marker yet, so nothing opens and nothing is stored.
PATH="$bin:$PATH" "$helper" || fail "kaadzos-welcome exited nonzero on the live session"
[ -s "$log" ] && fail "the live session must not open the welcome window"
[ -e "$seen" ] && fail "the live session must not write the seen marker"

# Installed system, first login: the window opens and names the shortcuts.
: > "$tmp/installed"
: > "$log"
PATH="$bin:$PATH" "$helper" || fail "kaadzos-welcome exited nonzero on the first login"
grep -Fq 'zenity [--info] [--title=Welcome to KaadzOS]' "$log" \
  || fail "the welcome window did not open with its title"
for needle in 'Start using KaadzOS' 'KAADZOS' 'Apps' 'Super + Enter' \
              'Super + comma' 'Super + Shift + S' 'Super + Shift + P' 'dock'; do
  grep -Fq -- "$needle" "$log" || fail "the welcome text is missing: $needle"
done
grep -Fqx 'welcome_seen=1' "$seen" || fail "the seen marker was not written"

# Second login: quiet, and the marker still holds one line.
: > "$log"
PATH="$bin:$PATH" "$helper" || fail "kaadzos-welcome exited nonzero on a later login"
[ -s "$log" ] && fail "the welcome window must not open twice"
[ "$(grep -c '^welcome_seen=1$' "$seen")" -eq 1 ] \
  || fail "the seen marker must hold one line"

# No zenity means no window, and the marker must stay unwritten so a session
# that does have zenity can still show it.
rm -f "$seen"
: > "$log"
PATH="$empty" "$helper" || fail "kaadzos-welcome exited nonzero without zenity"
[ -s "$log" ] && fail "the welcome window opened without zenity"
[ -e "$seen" ] && fail "the seen marker was written without a window"

[ "$failed" -eq 0 ] || exit 1
echo "welcome window is valid"
