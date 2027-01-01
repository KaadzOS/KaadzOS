#!/usr/bin/env bash
# Build the kaadzos-desktop .deb from the config/includes.chroot tree.
#
# Usage:
#   ci/build-desktop-package.sh <version> <output-dir>
#
# The package carries the KaadzOS desktop and theming files that an installed
# system gets from the ISO: the generated Sway config, the Waybar bar and dock,
# the per-user theme output, the desktop menu, the accent helper, the welcome
# window, the desktop-shortcut client and the desktop entries. It copies them
# from config/includes.chroot, which is the same tree the ISO ships, so there is
# one source of truth and no second copy to drift.
#
# It installs to the same paths as the image: /etc/skel/.config for new
# accounts, system-wide theme files under /etc and /usr, and the helpers under
# /usr/local. The postinst refreshes the copies of existing accounts on an
# installed system; the live session is never touched.
set -euo pipefail

version=${1:?usage: build-desktop-package.sh <version> <output-dir>}
out=${2:?usage: build-desktop-package.sh <version> <output-dir>}

case "$version" in
  ''|*[!0-9A-Za-z.+:~-]*)
    echo "error: invalid Debian version: $version" >&2
    exit 1
    ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
src="$root/config/includes.chroot"
mkdir -p "$out"
out=$(cd "$out" && pwd)
pkg="$out/kaadzos-desktop"

# Every shipped path, relative to the image root. Keep this list explicit: the
# test compares each entry with its config/includes.chroot counterpart.
files=(
  # System-wide theme files the desktop reads.
  etc/fonts/local.conf
  etc/gtk-3.0/settings.ini
  etc/gtk-4.0/settings.ini
  etc/qt6ct/colors/KaadzAMOLED.conf
  etc/xdg/xdg-desktop-portal/portals.conf
  # Per-user generated configuration and theme output.
  etc/skel/.config/sway/config
  etc/skel/.config/sway/config.d/00-default.conf
  etc/skel/.config/sway/config.d/README
  etc/skel/.config/waybar/config
  etc/skel/.config/waybar/style.css
  etc/skel/.config/waybar/dock.json
  etc/skel/.config/waybar/dock.css
  etc/skel/.config/foot/foot.ini
  etc/skel/.config/fuzzel/fuzzel.ini
  etc/skel/.config/mako/config
  etc/skel/.config/swaylock/config
  etc/skel/.config/gtk-3.0/gtk.css
  etc/skel/.config/gtk-4.0/gtk.css
  etc/skel/.config/qt6ct/qt6ct.conf
  etc/skel/.config/Thunar/uca.xml
  etc/skel/.config/mimeapps.list
  etc/skel/.config/user-dirs.dirs
  # Desktop entries. The installer entry is live-only and stays out.
  usr/share/applications/kaadzos-control.desktop
  usr/share/applications/kaadzos-network.desktop
  usr/share/applications/kaadzos-packages.desktop
  usr/share/applications/kaadzos-settings.desktop
  usr/share/applications/kaadzos-wallpaper.desktop
  # Fonts and wallpaper.
  usr/share/fonts/truetype/kaadzos/InterTight-Italic[wght].ttf
  usr/share/fonts/truetype/kaadzos/InterTight[wght].ttf
  usr/share/fonts/truetype/kaadzos/OFL.txt
  usr/share/backgrounds/kaadzos/wallpaper.png
  usr/share/backgrounds/kaadzos/wallpaper.svg
  # Boot login mark and line.
  usr/share/plymouth/themes/kaadzos/logo.png
  usr/share/plymouth/themes/kaadzos/line.png
  usr/share/plymouth/themes/kaadzos/kaadzos.plymouth
  usr/share/plymouth/themes/kaadzos/kaadzos.script
  usr/share/backgrounds/kaadzos/kaadzos-mark.png
  # Credits and desktop helpers.
  usr/share/doc/kaadzos-desktop/wallpaper-credits.md
  usr/local/bin/kaadzos-accent
  usr/local/bin/kaadzos-dock
  usr/local/bin/kaadzos-desktop
  usr/local/bin/kaadzos-desktop-app
  usr/local/bin/kaadzos-lock
  usr/local/bin/kaadzos-osd
  usr/local/bin/kaadzos-welcome
  usr/local/bin/kaadzos-welcome-terminal
  # Desktop action helpers. The GTK window calls these, so an installed
  # system that upgrades from a zenity build must get them too: without
  # them dpkg keeps the old /usr/local/bin copies from the ISO.
  usr/local/bin/kaadzos-settings
  usr/local/bin/kaadzos-control
  usr/local/bin/kaadzos-file-action
  usr/local/bin/kaadzos-network
  usr/local/bin/kaadzos-bluetooth
  usr/local/bin/kaadzos-packages
  usr/local/bin/kaadzos-search
  usr/local/bin/kaadzos-screenshot
  usr/local/bin/kaadzos-record
  usr/local/bin/kaadzos-opencode
  usr/local/bin/kaadzos-sway-keyboard
  usr/local/bin/kaadzos-session-ready
  usr/local/bin/kaadzos-clipboard
  usr/local/bin/kaadzos-update
  usr/local/libexec/kaadzos/desktop-icons.py
  usr/local/libexec/kaadzos/kaadzos-gui.py
  usr/local/libexec/kaadzos/kaadzos-bluetooth-gui.py
  usr/local/libexec/kaadzos/kaadzos-lock-image.py
  usr/local/libexec/kaadzos/kaadzos-network-gui.py
  usr/local/libexec/kaadzos/kaadzos-osd.py
)

# The seven final wallpapers are required source files. A missing asset must
# stop the package build instead of producing a desktop without its artwork.
for name in 01-orbital 02-alley 03-leaves 04-fuji 05-lamp 06-train 07-city; do
  files+=("usr/share/backgrounds/kaadzos/wallpapers/$name.png")
done

rm -rf "$pkg"
mkdir -p "$pkg/DEBIAN"

for rel in "${files[@]}"; do
  if [ ! -f "$src/$rel" ]; then
    echo "error: $rel is missing from config/includes.chroot" >&2
    exit 1
  fi
  mkdir -p "$pkg/$(dirname "$rel")"
  cp -p "$src/$rel" "$pkg/$rel"
done

# The helpers stay executable; dpkg --root-owner-group sets the owner.
chmod 0755 "$pkg/usr/local/bin/"* \
  "$pkg/usr/local/libexec/kaadzos/desktop-icons.py" \
  "$pkg/usr/local/libexec/kaadzos/kaadzos-gui.py" \
  "$pkg/usr/local/libexec/kaadzos/kaadzos-bluetooth-gui.py" \
  "$pkg/usr/local/libexec/kaadzos/kaadzos-lock-image.py" \
  "$pkg/usr/local/libexec/kaadzos/kaadzos-network-gui.py" \
  "$pkg/usr/local/libexec/kaadzos/kaadzos-osd.py"

cat > "$pkg/DEBIAN/postinst" <<'POSTINST'
#!/bin/sh
# kaadzos-desktop: install the desktop files for existing accounts.
#
# The package ships the same files the ISO puts in /etc/skel. A new account
# gets them from /etc/skel; an account that already exists keeps its own copy,
# so this script refreshes those copies.
#
# Rules:
# - Nothing happens in a live session. The live home is in RAM and the marker
#   /etc/kaadzos/installed exists only on an installed system.
# - No process is started and no unit is touched: the new desktop applies at
#   the next login.
# - User overrides sit outside these files (~/.config/sway/config.d/*.conf,
#   ~/.config/kaadzos/settings.conf and theme.conf), so they survive.
# - A replaced file is kept next to the new one as <name>.kaadzos-old.
#
# KAADZOS_ROOT is a test hook; a real install uses /.
set -eu

root=${KAADZOS_ROOT:-}

[ -f "$root/etc/kaadzos/installed" ] || exit 0

skel=$root/etc/skel
passwd=$root/etc/passwd
[ -d "$skel/.config" ] || exit 0
[ -r "$passwd" ] || exit 0

relfiles=$(cd "$skel" && find .config -type f | sort)

changed=0

while IFS=: read -r _ _ uid gid _ home _; do
  case $uid in
    ''|*[!0-9]*) continue ;;
  esac
  # Only real accounts: system users keep their own homes untouched.
  [ "$uid" -ge 1000 ] || continue
  [ -n "$home" ] || continue
  home_dir=$root$home
  [ -d "$home_dir" ] || continue

  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    rel=${rel#./}
    source_file=$skel/$rel
    dest=$home_dir/$rel
    if [ -f "$dest" ]; then
      cmp -s "$source_file" "$dest" && continue
      cp -p "$dest" "$dest.kaadzos-old"
      echo "kaadzos-desktop: updated $dest (previous copy kept as $dest.kaadzos-old)"
    else
      echo "kaadzos-desktop: added $dest"
    fi
    mkdir -p "$(dirname "$dest")"
    cp -p "$source_file" "$dest"
    # dpkg runs the postinst as root; keep an unprivileged test run working.
    if [ "$(id -u)" = 0 ]; then
      chown "$uid:$gid" "$dest"
    fi
    changed=$((changed + 1))
  done <<EOF
$relfiles
EOF
done < "$passwd"

if [ "$changed" -gt 0 ]; then
  echo "kaadzos-desktop: log out and back in to use the new desktop."
fi

exit 0
POSTINST

chmod 0755 "$pkg/DEBIAN/postinst"

# /etc files are conffiles; the /etc/skel defaults are not, because they are
# generated files that the next release should replace rather than prompt for.
cat > "$pkg/DEBIAN/conffiles" <<'CONFFILES'
/etc/fonts/local.conf
/etc/gtk-3.0/settings.ini
/etc/gtk-4.0/settings.ini
/etc/qt6ct/colors/KaadzAMOLED.conf
/etc/xdg/xdg-desktop-portal/portals.conf
CONFFILES

installed_size=$(du -sk "$pkg/etc" "$pkg/usr" | awk '{sum += $1} END {print sum}')

cat > "$pkg/DEBIAN/control" <<EOF
Package: kaadzos-desktop
Version: $version
Architecture: all
Depends: epiphany-browser, foot, fuzzel, gir1.2-gtk-3.0, gir1.2-gtklayershell-0.1, mako-notifier, python3-gi, python3-gi-cairo, sway, thunar, waybar, zenity
Maintainer: KaadzOS <kaadzos@users.noreply.github.com>
Section: x11
Priority: optional
Installed-Size: $installed_size
Description: KaadzOS desktop and theme files for an installed system
 This package carries the KaadzOS desktop that the ISO installs: the
 generated Sway configuration, the Waybar bar and bottom dock, the
 per-user theme output, the wallpaper grid, the analog desktop clock,
 the volume and brightness popup, the lock-screen styling, the K mark,
 the boot splash line, the accent colour helper, the first-login welcome
 window, the desktop shortcut icons and the desktop entries. It installs the same files as the image, and refreshes
 an existing account's copies on an installed system. The live session is
 never touched, and the package starts no process: the new desktop
 applies at the next login.
EOF

# Fixed timestamps keep the .deb reproducible for a given input tree.
find "$pkg" -exec touch -h -d '2026-01-01 00:00:00 UTC' {} +

dpkg-deb --build --root-owner-group "$pkg" \
  "$out/kaadzos-desktop_${version}_all.deb"

echo "built $out/kaadzos-desktop_${version}_all.deb"
