#!/bin/sh
# Checks for the seven wallpaper assets, the K mark and the places that name
# them. The files are required: a missing asset fails the test and the package
# build instead of leaving a desktop without its artwork.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
dir="$root/config/includes.chroot/usr/share/backgrounds/kaadzos"
walls="$dir/wallpapers"
sway="$root/config/includes.chroot/etc/skel/.config/sway/config"
gui="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-gui.py"
build="$root/ci/build-desktop-package.sh"
credits="$root/config/includes.chroot/usr/share/doc/kaadzos-desktop/wallpaper-credits.md"
mark="$dir/kaadzos-mark.png"
plymouth="$root/config/includes.chroot/usr/share/plymouth/themes/kaadzos/logo.png"

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

for name in 01-orbital 02-alley 03-leaves 04-fuji 05-lamp 06-train 07-city; do
  [ -f "$walls/$name.png" ] || fail "$name.png is missing"
  grep -Fq "\"$name.png\"" "$gui" \
    || fail "the wallpaper grid does not list $name.png"
  grep -Fq "$name" "$build" || fail "the package does not name $name.png"
done
[ -f "$mark" ] || fail "kaadzos-mark.png is missing"
[ -f "$plymouth" ] || fail "the Plymouth logo is missing"

# Every wallpaper must be the supplied 2560x1440 PNG. The mark must be a PNG
# with an alpha channel.
python3 - "$walls" "$mark" <<'PY' || failed=1
import glob
import os
import struct
import sys

walls, mark = sys.argv[1], sys.argv[2]
for path in sorted(glob.glob(os.path.join(walls, "*.png"))):
    if os.path.basename(path) == "README.md":
        continue
    head = open(path, "rb").read(26)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit("%s is not a PNG" % path)
    width, height = struct.unpack(">II", head[16:24])
    if (width, height) != (2560, 1440):
        raise SystemExit("%s is %dx%d, not 2560x1440" % (path, width, height))

head = open(mark, "rb").read(26)
if head[:8] != b"\x89PNG\r\n\x1a\n":
    raise SystemExit("kaadzos-mark.png is not a PNG")
depth, color = head[24], head[25]
if color != 6:
    raise SystemExit("the mark has no alpha channel (colour type %d)" % color)
print("seven 2560x1440 wallpapers and an alpha mark are valid")
PY

# The default must name the mountain photo, and the grid must read the installed
# folder. The old wallpaper paths stay in the package.
grep -Fq 'wallpapers/04-fuji.png fill' "$sway" \
  || fail "Sway must use the fuji wallpaper by default"
grep -Fq 'wallpapers/04-fuji.png fill' "$root/theme/generate.sh" \
  || fail "theme/generate.sh must generate the fuji default"
grep -Fq 'wallpapers/04-fuji.png' \
  "$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-lock-image.py" \
  || fail "the lock image fallback must be the fuji wallpaper"
if grep -Fq 'wallpapers/01-orbital.png fill' "$sway"; then
  fail "the orbital wallpaper must not be the default"
fi
grep -Fq 'WALLPAPER_DIR = "/usr/share/backgrounds/kaadzos/wallpapers"' "$gui" \
  || fail "the grid must read the installed wallpaper folder"

for credit in parco-chan andrew-neel clay-banks eric-stoynov andre-benz \
              andrew-schultz; do
  grep -Fq "$credit" "$credits" || fail "the credits are missing: $credit"
done

cmp -s "$mark" "$plymouth" || fail "the Plymouth logo is not the K mark"

# The K mark reaches the installer and the website too. The Calamares logo is
# the mark on transparency, and the site favicon and masthead mark come from
# the same file.
cal_logo="$root/config/includes.chroot/etc/calamares/branding/kaadzos/logo.png"
python3 - "$cal_logo" "$root/site/public/favicon.png" "$root/site/public/mark.png" <<'PY' || failed=1
import struct
import sys

for path in sys.argv[1:]:
    head = open(path, "rb").read(26)
    if head[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit("%s is not a PNG" % path)
    width, height = struct.unpack(">II", head[16:24])
    if head[25] != 6:
        raise SystemExit("%s has no alpha channel" % path)
    if width <= 0 or height <= 0:
        raise SystemExit("%s has no size" % path)

width, height = struct.unpack(">II", open(sys.argv[1], "rb").read(26)[16:24])
if (width, height) != (512, 512):
    raise SystemExit("the Calamares logo must be a 512x512 square")
print("the installer and site marks are valid")
PY

[ "$failed" -eq 0 ] || exit 1
echo "seven wallpapers and the K mark are valid"
