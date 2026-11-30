#!/bin/sh
# Functional checks for kaadzos-search without opening fuzzel or touching the
# host session. The fake fuzzel records the candidate stream and returns a
# chosen line; every dispatcher is a fake first in PATH.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-search"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
home="$tmp/home"
data="$tmp/data"
system="$tmp/system"
cache="$tmp/cache"
log="$tmp/commands.log"
candidates="$tmp/candidates"
fuzzel_state="$tmp/fuzzel.count"
mkdir -p "$bin" "$home/Documents" "$home/Pictures" "$home/.ssh" \
  "$home/project/node_modules" "$home/project/.git" \
  "$home/.local/share" "$home/.config/google-chrome" \
  "$data/applications" "$system/applications" "$cache"

export HOME="$home"
export XDG_DATA_HOME="$data"
export XDG_DATA_DIRS="$system"
export XDG_CACHE_HOME="$cache"
export KAADZOS_SEARCH_INDEX="$cache/search-content.tsv"
export PATH="$bin:$PATH"
export KAADZOS_TEST_LOG="$log"
export KAADZOS_TEST_CANDIDATES="$candidates"
export FAKE_FUZZEL_STATE="$fuzzel_state"

printf 'alpha needle project\n' > "$home/Documents/hello world.txt"
printf 'x' > "$home/Pictures/naïve.png"
printf 'secretneedle\n' > "$home/.ssh/secret.txt"
printf 'hiddentoken\n' > "$home/project/node_modules/hidden.js"
printf 'gittoken\n' > "$home/project/.git/config"
printf 'chrometoken\n' > "$home/.config/google-chrome/History"
printf 'envsecret\n' > "$home/Documents/.env"
printf 'keysecret\n' > "$home/Documents/key.pem"
printf 'x' > "$tmp/recent-only.txt"
bad=$(printf 'badnewlinefile\n.txt')
printf 'x' > "$home/$bad"

cat > "$data/applications/test.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Test App
Exec=true
EOF

cat > "$data/recently-used.xbel" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0">
  <bookmark href="file://$home/Documents/hello%20world.txt" />
  <bookmark href="file://$home/Pictures/na%C3%AFve.png" />
  <bookmark href="file://$tmp/recent-only.txt" />
</xbel>
EOF

write_logger() {
  name=$1
  cat > "$bin/$name" <<EOF
#!/bin/sh
{
  printf '%s' '$name'
  for arg in "\$@"; do printf ' [%s]' "\$arg"; done
  printf '\\n'
} >> "\$KAADZOS_TEST_LOG"
EOF
  chmod +x "$bin/$name"
}

for command in gio xdg-open kaadzos-settings kaadzos-control foot \
               w3m swaymsg swaylock kaadzos-install notify-send; do
  write_logger "$command"
done

cat > "$bin/kaadzos" <<'EOF'
#!/bin/sh
case ${1:-} in
  list) printf 'PACK         STATUS     DESCRIPTION\n'
        printf 'dev          available  Development\n' ;;
esac
EOF
chmod +x "$bin/kaadzos"

cat > "$bin/fuzzel" <<'EOF'
#!/bin/sh
cat > "$KAADZOS_TEST_CANDIDATES"
if [ -n "${FAKE_FUZZEL_SECOND:-}" ]; then
  count=$(cat "$FAKE_FUZZEL_STATE" 2>/dev/null || echo 0)
  count=${count:-0}
  count=$((count + 1))
  printf '%s\n' "$count" > "$FAKE_FUZZEL_STATE"
  if [ "$count" -ge 2 ]; then
    printf '%s\n' "$FAKE_FUZZEL_SECOND"
    exit 0
  fi
fi
if [ -n "${FAKE_FUZZEL_RAW:-}" ]; then
  printf '%s\n' "$FAKE_FUZZEL_RAW"
  exit 0
fi
if [ -n "${FAKE_FUZZEL_CHOICE:-}" ]; then
  printf '%s\n' "$FAKE_FUZZEL_CHOICE"
  exit 0
fi
exit 1
EOF
chmod +x "$bin/fuzzel"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

tab=$(printf '\t')

dash -n "$helper" || fail "kaadzos-search does not parse as POSIX sh"
if grep -Eq '^[[:space:]]*eval[[:space:]]' "$helper"; then
  fail "kaadzos-search must not use eval"
fi

reset_fuzzel() {
  rm -f "$fuzzel_state"
}

run_candidates() {
  : > "$candidates"
  : > "$log"
  reset_fuzzel
  FAKE_FUZZEL_CHOICE=
  FAKE_FUZZEL_RAW=
  FAKE_FUZZEL_SECOND=
  export FAKE_FUZZEL_CHOICE FAKE_FUZZEL_RAW FAKE_FUZZEL_SECOND
  if ! "$helper" >/dev/null 2>"$tmp/helper.err"; then
    fail "kaadzos-search exited nonzero while building candidates"
    sed 's/^/  err: /' "$tmp/helper.err" >&2
  fi
}

expect_candidate() {
  grep -Fq -- "$1" "$candidates" || {
    fail "missing candidate: $1"
    sed 's/^/  got: /' "$candidates" >&2
  }
}

expect_absent() {
  if grep -Fq -- "$1" "$candidates"; then
    fail "unexpected candidate: $1"
  fi
}

dispatch_test() {
  choice=$1
  expected=$2
  : > "$log"
  reset_fuzzel
  FAKE_FUZZEL_CHOICE=$choice
  FAKE_FUZZEL_RAW=
  FAKE_FUZZEL_SECOND=
  export FAKE_FUZZEL_CHOICE FAKE_FUZZEL_RAW FAKE_FUZZEL_SECOND
  if ! "$helper" >/dev/null 2>"$tmp/helper.err"; then
    fail "kaadzos-search exited nonzero for: $expected"
    sed 's/^/  err: /' "$tmp/helper.err" >&2
  fi
  grep -Fq -- "$expected" "$log" || {
    fail "expected command: $expected"
    sed 's/^/  got: /' "$log" >&2
  }
}

run_candidates
expect_candidate "App${tab}Test App${tab}$data/applications/test.desktop"
expect_candidate "File${tab}hello world.txt${tab}$home/Documents/hello world.txt"
expect_candidate "File${tab}naïve.png${tab}$home/Pictures/naïve.png"
expect_candidate "File${tab}recent-only.txt${tab}$tmp/recent-only.txt"
expect_candidate "Setting${tab}Appearance${tab}appearance"
expect_candidate "Setting${tab}Printers${tab}printers"
expect_candidate "Setting${tab}Hardware${tab}hardware"
expect_candidate "Setting${tab}Packages${tab}packages"
expect_candidate "Setting${tab}OpenCode${tab}opencode"
expect_candidate "Pack${tab}dev${tab}dev"
expect_candidate "Command${tab}Control Centre${tab}control"
expect_candidate "Command${tab}Install KaadzOS${tab}install"

for needle in secret.txt hidden.js '.git/config' 'google-chrome/History' badnewlinefile; do
  expect_absent "$needle"
done

if command -v rg >/dev/null 2>&1; then
  expect_candidate "Content${tab}hello world.txt"
  grep -Fq 'needle' "$candidates" || fail "content index lost the matching words"
  for needle in secretneedle hiddentoken gittoken chrometoken envsecret keysecret; do
    expect_absent "$needle"
  done
else
  echo "note: ripgrep is not installed; skipping content-index assertions" >&2
fi

: > "$candidates"
: > "$log"
reset_fuzzel
FAKE_FUZZEL_CHOICE=
FAKE_FUZZEL_RAW=
FAKE_FUZZEL_SECOND=
export FAKE_FUZZEL_CHOICE FAKE_FUZZEL_RAW FAKE_FUZZEL_SECOND
KAADZOS_SEARCH_NO_INDEX=1 "$helper" >/dev/null 2>"$tmp/helper.err" || \
  fail "kaadzos-search failed with the content index disabled"
if grep -Fq "Content${tab}" "$candidates"; then
  fail "KAADZOS_SEARCH_NO_INDEX did not suppress content candidates"
fi

dispatch_test "App${tab}Test App${tab}$data/applications/test.desktop" \
  "gio [launch] [$data/applications/test.desktop]"
dispatch_test "File${tab}hello world.txt${tab}$home/Documents/hello world.txt" \
  "xdg-open [$home/Documents/hello world.txt]"
dispatch_test "File${tab}naïve.png${tab}$home/Pictures/naïve.png" \
  "xdg-open [$home/Pictures/naïve.png]"
dispatch_test "Content${tab}hello world.txt — alpha needle project${tab}$home/Documents/hello world.txt" \
  "xdg-open [$home/Documents/hello world.txt]"
dispatch_test "Setting${tab}Display${tab}display" \
  "kaadzos-settings [display]"
dispatch_test "Setting${tab}Printers${tab}printers" \
  "kaadzos-settings [printers]"
dispatch_test "Setting${tab}OpenCode${tab}opencode" \
  "kaadzos-settings [opencode]"
dispatch_test "Pack${tab}dev${tab}dev" \
  "foot [-T] [Install dev] [-e] [kaadzos] [add] [dev]"
dispatch_test "Command${tab}Lock screen${tab}lock" \
  "swaylock [-f]"
dispatch_test "Command${tab}Control Centre${tab}control" \
  "kaadzos-control"
dispatch_test "Command${tab}Reload Sway${tab}reload" \
  "swaymsg [reload]"
dispatch_test "Command${tab}Install KaadzOS${tab}install" \
  "kaadzos-install"

: > "$log"
reset_fuzzel
FAKE_FUZZEL_CHOICE=
FAKE_FUZZEL_RAW=
FAKE_FUZZEL_SECOND=
export FAKE_FUZZEL_CHOICE FAKE_FUZZEL_RAW FAKE_FUZZEL_SECOND
"$helper" >/dev/null 2>&1 || fail "kaadzos-search exited nonzero on cancel"
if grep -Eq 'gio \[|xdg-open \[|kaadzos-settings \[|foot \[' "$log"; then
  fail "a cancelled search still dispatched an action"
fi

if command -v rg >/dev/null 2>&1; then
  : > "$log"
  reset_fuzzel
  FAKE_FUZZEL_CHOICE=
  FAKE_FUZZEL_RAW='needle'
  FAKE_FUZZEL_SECOND="Content${tab}hello world.txt${tab}$home/Documents/hello world.txt"
  export FAKE_FUZZEL_CHOICE FAKE_FUZZEL_RAW FAKE_FUZZEL_SECOND
  "$helper" >/dev/null 2>"$tmp/helper.err" || fail "content fallback failed"
  grep -Fq "xdg-open [$home/Documents/hello world.txt]" "$log" || {
    fail "content fallback did not dispatch the matched file"
    sed 's/^/  got: /' "$log" >&2
  }
fi

: > "$log"
reset_fuzzel
FAKE_FUZZEL_CHOICE=
FAKE_FUZZEL_SECOND=
FAKE_FUZZEL_RAW='c++ & sway'
export FAKE_FUZZEL_CHOICE FAKE_FUZZEL_SECOND FAKE_FUZZEL_RAW
"$helper" >/dev/null 2>"$tmp/helper.err" || fail "web fallback failed"
grep -Fq "foot [-T] [Web: c++ & sway] [-e] [w3m] [https://lite.duckduckgo.com/lite/?q=c%2B%2B%20%26%20sway]" "$log" || {
  fail "web fallback did not open the encoded DuckDuckGo URL in w3m"
  sed 's/^/  got: /' "$log" >&2
}

: > "$log"
reset_fuzzel
FAKE_FUZZEL_CHOICE=
FAKE_FUZZEL_SECOND=
FAKE_FUZZEL_RAW='no network'
export FAKE_FUZZEL_CHOICE FAKE_FUZZEL_SECOND FAKE_FUZZEL_RAW
KAADZOS_SEARCH_WEB=0 "$helper" >/dev/null 2>&1 || fail "disabled web search failed"
if grep -Eq 'foot \[|w3m \[|xdg-open \[' "$log"; then
  fail "KAADZOS_SEARCH_WEB=0 still opened a browser"
fi

: > "$log"
reset_fuzzel
FAKE_FUZZEL_CHOICE=
FAKE_FUZZEL_SECOND=
FAKE_FUZZEL_RAW='-danger'
export FAKE_FUZZEL_CHOICE FAKE_FUZZEL_SECOND FAKE_FUZZEL_RAW
"$helper" >/dev/null 2>&1 || fail "leading-dash web query failed"
if grep -Eq 'foot \[|w3m \[|xdg-open \[' "$log"; then
  fail "a leading-dash web query opened a browser"
fi

rm -f "$data/recently-used.xbel"
run_candidates
expect_candidate "File${tab}hello world.txt${tab}$home/Documents/hello world.txt"
expect_absent "File${tab}recent-only.txt${tab}$tmp/recent-only.txt"

reset_fuzzel
FAKE_FUZZEL_CHOICE="Bogus${tab}x${tab}y"
FAKE_FUZZEL_RAW=
FAKE_FUZZEL_SECOND=
export FAKE_FUZZEL_CHOICE FAKE_FUZZEL_RAW FAKE_FUZZEL_SECOND
if "$helper" >/dev/null 2>&1; then
  fail "an unknown candidate must be rejected"
fi

[ "$failed" -eq 0 ] || exit 1
echo "search candidates and dispatch are valid"
