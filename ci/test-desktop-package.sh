#!/usr/bin/env bash
# Build and inspect kaadzos-desktop without credentials or a network.
# Runs in the repo-test container as root; nothing is installed system-wide.
set -euo pipefail

# CI logs need a token; a check-run annotation is public, so report the failing
# line there as well.
trap 'rc=$?; echo "::error::ci/test-desktop-package.sh failed at line $LINENO (exit $rc)"' ERR

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "error: $*" >&2
  exit 1
}

echo "== build the package =="
bash "$root/ci/build-desktop-package.sh" 0.5.8 "$tmp/debs"
deb="$tmp/debs/kaadzos-desktop_0.5.8_all.deb"
test -f "$deb" || fail "the .deb was not built"

echo "== check the control metadata =="
test "$(dpkg-deb -f "$deb" Package)" = kaadzos-desktop
test "$(dpkg-deb -f "$deb" Version)" = 0.5.8
test "$(dpkg-deb -f "$deb" Architecture)" = all
depends=$(dpkg-deb -f "$deb" Depends)
for dep in python3-gi python3-gi-cairo gir1.2-gtk-3.0 gir1.2-gtklayershell-0.1 \
           sway waybar foot fuzzel thunar epiphany-browser zenity mako-notifier; do
  case ", $depends," in
    *", $dep,"*) ;;
    *) fail "the package must depend on $dep (Depends: $depends)" ;;
  esac
done

echo "== every shipped file matches config/includes.chroot =="
dpkg-deb -x "$deb" "$tmp/root"
count=0
while IFS= read -r path; do
  src="$root/config/includes.chroot$path"
  [ -f "$src" ] || fail "$path is not in config/includes.chroot"
  cmp "$src" "$tmp/root$path" || fail "$path differs from the image copy"
  count=$((count + 1))
done < <(cd "$tmp/root" && find . -type f | sed 's/^\.//' | sort)
[ "$count" -ge 30 ] || fail "only $count files were shipped; the list looks short"

echo "== the desktop pieces are present =="
for path in \
  /etc/skel/.config/sway/config \
  /etc/skel/.config/waybar/config \
  /etc/skel/.config/waybar/dock.json \
  /etc/skel/.config/waybar/dock.css \
  /usr/share/applications/kaadzos-settings.desktop \
  /usr/share/applications/kaadzos-wallpaper.desktop \
  /usr/local/bin/kaadzos-desktop \
  /usr/local/bin/kaadzos-accent \
  /usr/local/bin/kaadzos-dock \
  /usr/local/bin/kaadzos-lock \
  /usr/local/bin/kaadzos-osd \
  /usr/local/bin/kaadzos-welcome \
  /usr/local/bin/kaadzos-desktop-app \
  /usr/local/libexec/kaadzos/desktop-icons.py \
  /usr/local/libexec/kaadzos/kaadzos-gui.py \
  /usr/local/libexec/kaadzos/kaadzos-lock-image.py \
  /usr/local/libexec/kaadzos/kaadzos-osd.py \
  /usr/share/doc/kaadzos-desktop/wallpaper-credits.md \
  /usr/share/plymouth/themes/kaadzos/logo.png \
  /usr/share/plymouth/themes/kaadzos/line.png \
  /usr/share/plymouth/themes/kaadzos/kaadzos.script \
  /usr/share/backgrounds/kaadzos/kaadzos-mark.png \
  /usr/share/backgrounds/kaadzos/wallpaper.png; do
  [ -f "$tmp/root$path" ] || fail "$path is missing"
done
test -x "$tmp/root/usr/local/bin/kaadzos-lock" \
  || fail "the lock wrapper must be executable"
test -x "$tmp/root/usr/local/bin/kaadzos-osd" \
  || fail "the OSD wrapper must be executable"
test -x "$tmp/root/usr/local/libexec/kaadzos/kaadzos-osd.py" \
  || fail "the OSD client must be executable"
test -x "$tmp/root/usr/local/libexec/kaadzos/kaadzos-lock-image.py" \
  || fail "the lock image helper must be executable"
for name in 01-orbital 02-alley 03-leaves 04-fuji 05-lamp 06-train 07-city; do
  src="$root/config/includes.chroot/usr/share/backgrounds/kaadzos/wallpapers/$name.png"
  [ -f "$src" ] || fail "the source wallpaper $name.png is missing"
  test -f "$tmp/root/usr/share/backgrounds/kaadzos/wallpapers/$name.png" \
    || fail "the wallpaper $name.png is missing from the package"
done
test -x "$tmp/root/usr/local/bin/kaadzos-desktop-app" \
  || fail "the icon wrapper must be executable"
test -x "$tmp/root/usr/local/bin/kaadzos-dock" \
  || fail "the dock launcher must be executable"
grep -Fq 'dock.json' "$tmp/root/usr/local/bin/kaadzos-dock" \
  || fail "the dock launcher must start Waybar with the dock config"
test -x "$tmp/root/usr/local/libexec/kaadzos/desktop-icons.py" \
  || fail "the icon client must be executable"
test -x "$tmp/root/usr/local/libexec/kaadzos/kaadzos-gui.py" \
  || fail "the settings window must be executable"
test -x "$tmp/root/usr/local/libexec/kaadzos/kaadzos-network-gui.py" \
  || fail "the network window must be executable"
test -x "$tmp/root/usr/local/libexec/kaadzos/kaadzos-bluetooth-gui.py" \
  || fail "the Bluetooth page must be executable"
grep -Fq 'kaadzos-network-gui.py' "$tmp/root/usr/local/bin/kaadzos-network" \
  || fail "the packaged kaadzos-network must open the GTK window"
grep -Fq 'kaadzos-bluetooth-gui.py' "$tmp/root/usr/local/bin/kaadzos-bluetooth" \
  || fail "the packaged kaadzos-bluetooth must open the GTK page"

echo "== the action helpers ship with the window =="
# The window is only the front end: the helpers behind every row must ship
# in the same package, or an installed system keeps its old ISO copies.
for path in \
  /usr/local/bin/kaadzos-settings \
  /usr/local/bin/kaadzos-control \
  /usr/local/bin/kaadzos-file-action \
  /usr/local/bin/kaadzos-clipboard \
  /usr/local/bin/kaadzos-update \
  /usr/local/libexec/kaadzos/kaadzos-gui.py \
  /usr/local/libexec/kaadzos/kaadzos-network-gui.py \
  /usr/local/libexec/kaadzos/kaadzos-bluetooth-gui.py; do
  [ -f "$tmp/root$path" ] || fail "$path is missing"
done
test -x "$tmp/root/usr/local/bin/kaadzos-settings" \
  || fail "kaadzos-settings must be executable"
test -x "$tmp/root/usr/local/bin/kaadzos-control" \
  || fail "kaadzos-control must be executable"
test -x "$tmp/root/usr/local/bin/kaadzos-clipboard" \
  || fail "kaadzos-clipboard must be executable"
test -x "$tmp/root/usr/local/bin/kaadzos-update" \
  || fail "kaadzos-update must be executable"
grep -Fq 'kaadzos-gui.py' "$tmp/root/usr/local/bin/kaadzos-settings" \
  || fail "the packaged kaadzos-settings must open the GTK window"

echo "== live-only files stay out =="
for path in \
  /usr/share/applications/kaadzos-install.desktop \
  /etc/calamares/settings.conf \
  /etc/skel/.profile; do
  test ! -e "$tmp/root$path" || fail "$path must not ship in this package"
done

echo "== the Sway config keeps the desktop autostart =="
sway="$tmp/root/etc/skel/.config/sway/config"
grep -q '^exec /usr/local/bin/kaadzos-desktop-app$' "$sway" \
  || fail "the Sway config must start the desktop icons"
grep -q '^exec /usr/local/bin/kaadzos-lock prep$' "$sway" \
  || fail "the Sway config must prepare the lock wallpaper"
grep -q '^exec /usr/local/bin/kaadzos-desktop watch$' "$sway" \
  || fail "the Sway config must start the desktop-click watcher"
grep -q '^exec /usr/local/bin/kaadzos-update daemon$' "$sway" \
  || fail "the Sway config must start the update checker"
grep -q 'swaybar_command /usr/local/bin/kaadzos-dock' "$sway" \
  || fail "the Sway config must own the dock bar"
grep -Fq 'bindsym $mod+Shift+w exec kaadzos-settings wallpapers' "$sway" \
  || fail "the Sway config must bind Super+Shift+W to the wallpaper grid"

echo "== conffiles: the /etc files only =="
conffiles=$(dpkg-deb -I "$deb" conffiles | sort)
expected=$(printf '%s\n' \
  /etc/fonts/local.conf \
  /etc/gtk-3.0/settings.ini \
  /etc/gtk-4.0/settings.ini \
  /etc/qt6ct/colors/KaadzAMOLED.conf \
  /etc/xdg/xdg-desktop-portal/portals.conf | sort)
test "$conffiles" = "$expected" || {
  echo "got: $conffiles" >&2
  fail "the conffile list is wrong"
}
if printf '%s\n' "$conffiles" | grep -q '^/etc/skel/'; then
  fail "the /etc/skel defaults must not be conffiles"
fi

echo "== extract the maintainer script =="
dpkg-deb -e "$deb" "$tmp/ctl"

# A fake installed root: the marker, passwd with two accounts, and old copies
# of the generated files.
make_root() {
  fake=$1
  rm -rf "$fake"
  mkdir -p "$fake/etc/kaadzos" "$fake/etc/skel" "$fake/home/kaadz/.config/sway"
  cp -R "$tmp/root/etc/skel/." "$fake/etc/skel/"
  printf 'root:x:0:0:root:/root:/bin/sh\nkaadz:x:1000:1000:Kaadz:/home/kaadz:/bin/sh\n' \
    > "$fake/etc/passwd"
}

echo "== postinst does nothing in a live session =="
make_root "$tmp/live"
printf 'set $mod Mod4\n# an old copy\n' > "$tmp/old-sway"
cp "$tmp/old-sway" "$tmp/live/home/kaadz/.config/sway/config"
KAADZOS_ROOT="$tmp/live" sh "$tmp/ctl/postinst" configure
cmp -s "$tmp/live/home/kaadz/.config/sway/config" "$tmp/old-sway" \
  || fail "the live session home must stay untouched"
test ! -e "$tmp/live/etc/kaadzos/installed" \
  || fail "postinst must not create the installed marker"

echo "== postinst refreshes an installed account =="
make_root "$tmp/sys"
: > "$tmp/sys/etc/kaadzos/installed"
cp "$tmp/old-sway" "$tmp/sys/home/kaadz/.config/sway/config"
# Two accounts: the second one is a system user and keeps its home.
printf 'sshd:x:110:65534:sshd:/home/kaadz:/usr/sbin/nologin\n' \
  >> "$tmp/sys/etc/passwd"
out=$(KAADZOS_ROOT="$tmp/sys" sh "$tmp/ctl/postinst" configure)
printf '%s\n' "$out" | grep -q 'log out and back in' \
  || fail "postinst must tell the user to log out"

sway_user=$tmp/sys/home/kaadz/.config/sway/config
cmp -s "$sway_user" "$tmp/root/etc/skel/.config/sway/config" \
  || fail "the user's Sway config was not refreshed"
cmp -s "$sway_user.kaadzos-old" "$tmp/old-sway" \
  || fail "the previous Sway config was not kept"
cmp -s "$tmp/sys/home/kaadz/.config/waybar/dock.json" \
  "$tmp/root/etc/skel/.config/waybar/dock.json" \
  || fail "the dock config was not added"
if [ "$(id -u)" = 0 ]; then
  test "$(stat -c %u "$sway_user")" = 1000 \
    || fail "the refreshed file must belong to the account"
fi

echo "== a second run changes nothing =="
first=$(cat "$sway_user")
out=$(KAADZOS_ROOT="$tmp/sys" sh "$tmp/ctl/postinst" configure)
test "$first" = "$(cat "$sway_user")"
if printf '%s\n' "$out" | grep -q 'log out and back in'; then
  fail "an unchanged second run must not ask for a logout"
fi

echo "== user choices survive the refresh =="
mkdir -p "$tmp/sys/home/kaadz/.config/kaadzos" \
  "$tmp/sys/home/kaadz/.config/sway/config.d"
printf 'accent=blue\n' > "$tmp/sys/home/kaadz/.config/kaadzos/theme.conf"
printf 'output * bg #000000 solid_color\n' \
  > "$tmp/sys/home/kaadz/.config/sway/config.d/30-wallpaper.conf"
KAADZOS_ROOT="$tmp/sys" sh "$tmp/ctl/postinst" configure >/dev/null
test "$(cat "$tmp/sys/home/kaadz/.config/kaadzos/theme.conf")" = accent=blue \
  || fail "theme.conf must survive"
test -f "$tmp/sys/home/kaadz/.config/sway/config.d/30-wallpaper.conf" \
  || fail "config.d overrides must survive"

echo "== postinst never starts a process =="
if grep -Eq 'systemctl (start|restart|reload)|pkill|kaadzos-desktop-app|waybar ' \
    "$tmp/ctl/postinst"; then
  fail "postinst must not start or restart anything"
fi

echo "== desktop package test passed =="
