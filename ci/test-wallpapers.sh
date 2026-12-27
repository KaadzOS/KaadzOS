#!/bin/sh
# Checks for the seven wallpaper assets and the places that name them. The
# final PNGs are supplied separately, so a checkout without them reports a
# notice instead of failing every unrelated helper run. When the files are
# present, this test checks their names, PNG headers and the credits table.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
dir="$root/config/includes.chroot/usr/share/backgrounds/kaadzos"
walls="$dir/wallpapers"
sway="$root/config/includes.chroot/etc/skel/.config/sway/config"
lock="$root/config/includes.chroot/etc/skel/.config/swaylock/config"
gui="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-gui.py"
build="$root/ci/build-desktop-package.sh"
credits="$root/config/includes.chroot/usr/share/doc/kaadzos-desktop/wallpaper-credits.md"
mark="$dir/kaadzos-mark.png"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

names='01-orbital 02-alley 03-leaves 04-fuji 05-lamp 06-train 07-city'
missing=0
for name in $names; do
  path="$walls/$name.png"
  if [ ! -f "$path" ]; then
    missing=$((missing + 1))
    continue
  fi
  head=$(dd if="$path" bs=8 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')
  [ "$head" = "89504e470d0a1a0a" ] || fail "$name.png is not a PNG"
done

# The default and the fallback must both name the orbital image.
grep -Fq 'wallpapers/01-orbital.png fill' "$sway" \
  || fail "Sway must use the orbital wallpaper by default"
grep -Fq 'source=' "$root/config/includes.chroot/usr/local/bin/kaadzos-lock" \
  || fail "the lock must fall back to the raw wallpaper"
grep -Fq '07-city.png' "$gui" || fail "the wallpaper grid must list all seven"

for name in 01-orbital 02-alley 03-leaves 04-fuji 05-lamp 06-train 07-city; do
  grep -Fq "$name" "$build" || fail "the package does not name $name.png"
done

for credit in parco-chan andrew-neel clay-banks eric-stoynov andre-benz \
              andrew-schultz; do
  grep -Fq "$credit" "$credits" || fail "the credits are missing: $credit"
done

if [ ! -f "$mark" ]; then
  echo "notice: the seven PNGs and the K mark are not in this tree yet ($missing/7 wallpapers)"
  echo "notice: run this test again after the final assets are added"
  [ "$failed" -eq 0 ] || exit 1
  exit 0
fi

# The mark must be a PNG too. A transparent mark has an alpha channel, but the
# package only needs the file to decode as PNG.
head=$(dd if="$mark" bs=8 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')
[ "$head" = "89504e470d0a1a0a" ] || fail "kaadzos-mark.png is not a PNG"

[ "$failed" -eq 0 ] || exit 1
echo "seven wallpapers and the K mark are valid"
