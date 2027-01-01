#!/bin/sh
# Functional checks for kaadzos-accent. Every external command is a fake first
# in PATH and XDG_CONFIG_HOME points at a throwaway tree seeded from skel, so
# the host session is never touched. The test covers the stored choice, the
# generated Sway override, the Waybar marker block, the fuzzel colours, the GTK
# accent and the live reload commands.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-accent"
skel="$root/config/includes.chroot/etc/skel/.config"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
bin="$tmp/bin"
home="$tmp/home"
config="$tmp/config"
log="$tmp/commands.log"
mkdir -p "$bin" "$home" "$config"

export HOME="$home"
export XDG_CONFIG_HOME="$config"
export PATH="$bin:$PATH"
export KAADZOS_TEST_LOG="$log"

# Seed the files a first login copies from skel.
mkdir -p "$config/waybar" "$config/fuzzel" "$config/gtk-3.0" \
  "$config/gtk-4.0" "$config/mako" "$config/swaylock"
cp "$skel/waybar/style.css" "$config/waybar/style.css"
cp "$skel/waybar/dock.json" "$config/waybar/dock.json"
cp "$skel/waybar/dock.css" "$config/waybar/dock.css"
cp "$skel/fuzzel/fuzzel.ini" "$config/fuzzel/fuzzel.ini"
cp "$skel/gtk-3.0/gtk.css" "$config/gtk-3.0/gtk.css"
cp "$skel/gtk-4.0/gtk.css" "$config/gtk-4.0/gtk.css"
cp "$skel/mako/config" "$config/mako/config"
cp "$skel/swaylock/config" "$config/swaylock/config"

write_logger() {
  name=$1
  cat > "$bin/$name" <<EOF
#!/bin/sh
{
  printf '%s' '$name'
  for arg in "\$@"; do printf ' [%s]' "\$arg"; done
  printf '\\\\n'
} >> "\$KAADZOS_TEST_LOG"
EOF
  chmod +x "$bin/$name"
}

for command in swaymsg pkill waybar notify-send fuzzel makoctl; do
  write_logger "$command"
done

cat > "$bin/zenity" <<'EOF'
#!/bin/sh
{
  printf 'zenity'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$KAADZOS_TEST_LOG"
for arg in "$@"; do
  case $arg in
    --list) printf '%s\n' "${FAKE_ZENITY_CHOICE:-}"; exit 0 ;;
  esac
done
exit 0
EOF
chmod +x "$bin/zenity"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

expect() {
  grep -Fq -- "$1" "$log" || {
    fail "expected command: $1"
    sed 's/^/  got: /' "$log" >&2
  }
}

dash -n "$helper" || fail "kaadzos-accent does not parse as POSIX sh"

theme="$config/kaadzos/theme.conf"
borders="$config/sway/config.d/30-accent.conf"
style="$config/waybar/style.css"
fuzzel="$config/fuzzel/fuzzel.ini"
gtk3="$config/gtk-3.0/gtk.css"

# The default is white before a user stores a choice.
[ "$("$helper" show)" = white ] || fail "the default accent must be white"

: > "$log"
"$helper" green >/dev/null 2>&1 || fail "kaadzos-accent green exited nonzero"

grep -Fqx 'accent=green' "$theme" || fail "the accent choice was not persisted"

grep -Fqx 'client.focused #22c55e #0a0a0a #ffffff #292929 #292929' "$borders" \
  || fail "the Sway floating-window border override was not written"
expect 'swaymsg [client.focused #22c55e #0a0a0a #ffffff #292929 #292929]'
expect 'pkill [-x] [waybar]'
expect 'swaymsg [exec waybar]'
expect 'swaymsg [reload]'
expect 'swaymsg [bar mode hide dock]'

if [ "$(grep -c 'kaadzos-accent-begin' "$style")" -ne 1 ] \
   || [ "$(grep -c 'kaadzos-accent-end' "$style")" -ne 1 ]; then
  fail "the Waybar stylesheet must hold exactly one accent block"
fi
grep -Fq '    background: #22c55e;' "$style" \
  || fail "the Waybar accent block did not take the new colour"
grep -Fq '    color: #000000;' "$style" \
  || fail "the Waybar accent block must keep black text on the accent"
grep -Fq '#custom-apps:hover' "$style" \
  || fail "the Waybar accent block must carry the app button hover"
if grep -Fq 'kaadzos-accent-begin' "$skel/waybar/style.css" \
   && ! grep -Fq '#custom-install' "$style"; then
  fail "the Waybar accent block dropped #custom-install"
fi

# The dock is a second Waybar instance with its own stylesheet, so the same
# choice has to reach dock.css through its own marker block.
dockstyle="$config/waybar/dock.css"
if [ "$(grep -c 'kaadzos-accent-begin' "$dockstyle")" -ne 1 ] \
   || [ "$(grep -c 'kaadzos-accent-end' "$dockstyle")" -ne 1 ]; then
  fail "the dock stylesheet must hold exactly one accent block"
fi
grep -Fq '#custom-terminal:hover' "$dockstyle" \
  || fail "the dock accent block is missing the terminal hover"
grep -Fq '    color: #22c55e;' "$dockstyle" \
  || fail "the dock accent block did not take the new colour"

grep -Fqx 'match=22c55eff' "$fuzzel" || fail "fuzzel match did not take the accent"
grep -Fqx 'prompt=22c55eff' "$fuzzel" || fail "fuzzel prompt did not take the accent"
grep -Fqx 'selection=22c55eee' "$fuzzel" || fail "fuzzel selection did not take the accent"
grep -Fqx 'selection-text=000000ff' "$fuzzel" \
  || fail "fuzzel selection text must stay black"

# Notifications and the lock screen carry the accent in their own marker
# blocks. Their later urgency overrides must survive the rewrite.
mako="$config/mako/config"
swaylock="$config/swaylock/config"
for file in "$mako" "$swaylock"; do
  if [ "$(grep -c 'kaadzos-accent-begin' "$file")" -ne 1 ] \
     || [ "$(grep -c 'kaadzos-accent-end' "$file")" -ne 1 ]; then
    fail "$file must hold exactly one accent block"
  fi
done
sed -n '/kaadzos-accent-begin/,/kaadzos-accent-end/p' "$mako" \
  | grep -Fqx 'border-color=#22c55e' \
  || fail "the mako accent border did not take the new colour"
sed -n '/kaadzos-accent-begin/,/kaadzos-accent-end/p' "$mako" \
  | grep -Fqx 'progress-color=over #22c55e' \
  || fail "the mako progress colour did not take the new colour"
grep -Fqx '[urgency=high]' "$mako" \
  || fail "the mako urgency section was lost"
sed -n '/kaadzos-accent-begin/,/kaadzos-accent-end/p' "$swaylock" \
  | grep -Fqx 'ring-color=22c55e' \
  || fail "the swaylock ring did not take the new colour"
sed -n '/kaadzos-accent-begin/,/kaadzos-accent-end/p' "$swaylock" \
  | grep -Fqx 'key-hl-color=22c55e' \
  || fail "the swaylock key highlight did not take the new colour"
expect 'makoctl [reload]'

grep -Fqx '@define-color accent_bg_color #22c55e;' "$gtk3" \
  || fail "the GTK accent colour was not updated"
grep -Fqx '@define-color theme_selected_fg_color #000000;' "$gtk3" \
  || fail "the GTK selected text colour must stay black"

[ "$("$helper" show)" = green ] || fail "kaadzos-accent show did not report green"

# A repeated choice must not duplicate the stored line or the marker block.
"$helper" green >/dev/null 2>&1 || fail "kaadzos-accent green is not idempotent"
if [ "$(grep -c '^accent=' "$theme")" -ne 1 ]; then
  fail "a repeated choice duplicated the stored accent"
fi

if [ "$(grep -c 'kaadzos-accent-begin' "$style")" -ne 1 ]; then
  fail "a repeated choice duplicated the Waybar accent block"
fi
for file in "$mako" "$swaylock"; do
  if [ "$(grep -c 'kaadzos-accent-begin' "$file")" -ne 1 ]; then
    fail "a repeated choice duplicated the accent block in $file"
  fi
done

# Every listed colour resolves to a value.
for colour in white green yellow orange blue; do
  "$helper" "$colour" >/dev/null 2>&1 || fail "kaadzos-accent $colour exited nonzero"
done
grep -Fqx 'accent=blue' "$theme" || fail "the last colour was not stored"

# An unknown colour is refused and changes nothing.
: > "$log"
if "$helper" purple >/dev/null 2>&1; then
  fail "an unknown accent colour must be refused"
fi
grep -Fqx 'accent=blue' "$theme" || fail "a refused colour changed the stored accent"
if grep -Fq 'client.focused' "$log"; then
  fail "a refused colour still applied a border colour"
fi

# The picker feeds the same path.
FAKE_ZENITY_CHOICE=orange
export FAKE_ZENITY_CHOICE
: > "$log"
"$helper" >/dev/null 2>&1 || fail "the accent picker exited nonzero"
expect 'zenity [--list] [--radiolist] [--title=Accent colour]'
grep -Fqx 'accent=orange' "$theme" || fail "the picked colour was not stored"

# A cancelled picker changes nothing.
FAKE_ZENITY_CHOICE=''
export FAKE_ZENITY_CHOICE
: > "$log"
"$helper" >/dev/null 2>&1 || fail "a cancelled picker exited nonzero"
grep -Fqx 'accent=orange' "$theme" || fail "a cancelled picker changed the accent"

if "$helper" nonsense >/dev/null 2>&1; then
  fail "an unknown action must be refused"
fi

[ "$failed" -eq 0 ] || exit 1
echo "accent colour actions are valid"
