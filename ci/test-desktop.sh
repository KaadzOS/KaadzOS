#!/bin/sh
# Static desktop checks shared by the build and pack-test jobs. These catch a
# broken generated config or helper before the long ISO build and boot matrix.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
waybar="$root/config/includes.chroot/etc/skel/.config/waybar/config"
style="$root/config/includes.chroot/etc/skel/.config/waybar/style.css"
sway="$root/config/includes.chroot/etc/skel/.config/sway/config"
sway_overrides="$root/config/includes.chroot/etc/skel/.config/sway/config.d"
helper="$root/config/includes.chroot/usr/local/bin/kaadzos-bluetooth"
network="$root/config/includes.chroot/usr/local/bin/kaadzos-network"
network_desktop="$root/config/includes.chroot/usr/share/applications/kaadzos-network.desktop"
control="$root/config/includes.chroot/usr/local/bin/kaadzos-control"
control_desktop="$root/config/includes.chroot/usr/share/applications/kaadzos-control.desktop"
settings="$root/config/includes.chroot/usr/local/bin/kaadzos-settings"
settings_desktop="$root/config/includes.chroot/usr/share/applications/kaadzos-settings.desktop"
gui_py="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-gui.py"
packages_cli="$root/config/includes.chroot/usr/local/bin/kaadzos-packages"
packages_desktop="$root/config/includes.chroot/usr/share/applications/kaadzos-packages.desktop"
search="$root/config/includes.chroot/usr/local/bin/kaadzos-search"
cal_brand="$root/config/includes.chroot/etc/calamares/branding/kaadzos"
install_desktop="$root/config/includes.chroot/usr/share/applications/kaadzos-install.desktop"
installer_shots="$root/site/public/shots"
portal_conf="$root/config/includes.chroot/etc/xdg/xdg-desktop-portal/portals.conf"
session_ready="$root/config/includes.chroot/usr/local/bin/kaadzos-session-ready"
sway_session="$root/config/includes.chroot/usr/local/bin/kaadzos-sway-session"
install_cli="$root/config/includes.chroot/usr/local/bin/kaadzos-install"
hook="$root/config/hooks/live/0800-bluetooth.hook.chroot"
packages="$root/config/package-lists/base.list.chroot"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required for the Waybar JSON check" >&2
  exit 1
fi

failed=0
fail() {
  echo "FAIL: $*" >&2
  failed=1
}

# The Waybar config is JSON, not a shell fragment, so parse it for real.
if ! python3 -m json.tool "$waybar" >/dev/null; then
  fail "Waybar config does not parse as JSON"
fi

# The Bluetooth module must be in the bar and wired to the shared helper.
for needle in '"bluetooth"' 'kaadzos-bluetooth manager' 'kaadzos-bluetooth toggle'; do
  grep -q -- "$needle" "$waybar" || fail "Waybar config is missing: $needle"
  grep -q -- "$needle" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate: $needle"
done

# State styling covers powered-off, unavailable and scanning.
for state in '#bluetooth.connected' '#bluetooth.discovering' '#bluetooth.off' \
             '#bluetooth.no-controller' '#bluetooth.disabled'; do
  grep -q -- "$state" "$style" || fail "Waybar style is missing: $state"
  grep -q -- "$state" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate: $state"
done

# The Sway binding must exist exactly once; a duplicate would trip swaynag.
count=$(grep -c '^bindsym \$mod+x exec kaadzos-bluetooth manager$' "$sway" || true)
[ "$count" -eq 1 ] || fail "Sway config needs exactly one \$mod+x Bluetooth binding"

# User overrides: only *.conf is included, the README stays inert, and the
# default file keeps the glob matching before settings writes anything.
grep -Fqx 'include ~/.config/sway/config.d/*.conf' "$sway" \
  || fail "Sway config must include the per-user config.d overrides"
grep -Fq 'include ~/.config/sway/config.d/*.conf' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the config.d include"
[ -f "$sway_overrides/README" ] || fail "config.d/README is missing"
[ -f "$sway_overrides/00-default.conf" ] || fail "config.d/00-default.conf is missing"

# New helpers and hooks are POSIX sh and executable in the image.
for script in "$helper" "$hook"; do
  [ -x "$script" ] || fail "$script is not executable"
  dash -n "$script" || fail "$script does not parse as POSIX sh"
done
dash -n "$session_ready" || fail "kaadzos-session-ready does not parse as POSIX sh"

# Never call bluetoothctl unbounded: when bluetoothd is inactive (no adapter)
# the client waits for the daemon instead of returning.
grep -q 'timeout 10 bluetoothctl' "$helper" \
  || fail "kaadzos-bluetooth must bound bluetoothctl with a timeout"
if grep -Eq '^[[:space:]]*bluetoothctl[[:space:]]' "$helper"; then
  fail "kaadzos-bluetooth calls bluetoothctl without a timeout"
fi
grep -q 'timeout 5 bluetoothctl list' "$session_ready" \
  || fail "kaadzos-session-ready must bound bluetoothctl list with a timeout"

# The Bluetooth packages must actually be part of the base list.
for package in bluez blueman dconf-gsettings-backend libglib2.0-bin; do
  grep -qx -- "$package" "$packages" || fail "base.list.chroot is missing: $package"
done

# Control centre: one helper, one launcher, one Sway binding and four Waybar
# modules. The modules must also be generated, so a theme regeneration cannot
# silently drop them from the committed skel config.
[ -x "$control" ] || fail "$control is not executable"
dash -n "$control" || fail "kaadzos-control does not parse as POSIX sh"
[ -f "$control_desktop" ] || fail "$control_desktop is missing"
grep -qx '^Exec=kaadzos-control$' "$control_desktop" \
  || fail "control desktop entry must run kaadzos-control"

count=$(grep -c '^bindsym \$mod+Shift+s exec kaadzos-control$' "$sway" || true)
[ "$count" -eq 1 ] || fail "Sway config needs exactly one \$mod+Shift+s control binding"
grep -Fq 'bindsym \$mod+Shift+s exec kaadzos-control' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the control binding"

for module in '"custom/control"' '"backlight"' '"power-profiles-daemon"' \
              '"idle_inhibitor"'; do
  grep -q -- "$module" "$waybar" || fail "Waybar config is missing: $module"
  grep -q -- "$module" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate: $module"
done
grep -q '"on-click": "kaadzos-control"' "$waybar" \
  || fail "Waybar control module is not wired to kaadzos-control"
grep -q '"on-click": "kaadzos-control power"' "$waybar" \
  || fail "Waybar battery click must open the power section"
grep -q 'kaadzos-control power-profile' "$waybar" \
  || fail "Waybar power profile click is not wired to kaadzos-control"

for state in '#custom-control' '#backlight' '#power-profiles-daemon' \
             '#idle_inhibitor'; do
  grep -q -- "$state" "$style" || fail "Waybar style is missing: $state"
  grep -q -- "$state" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate: $state"
done

# The helper must probe optional commands instead of assuming they exist.
for tool in wpctl powerprofilesctl upower brightnessctl wlsunset; do
  grep -q "have $tool" "$control" \
    || fail "kaadzos-control must guard $tool with a command probe"
done

# Control centre packages belong to the base list, not a pack.
for package in upower power-profiles-daemon wlsunset zenity; do
  grep -qx -- "$package" "$packages" || fail "base.list.chroot is missing: $package"
done

# Network: one graphical picker, one desktop entry, one free Sway binding and
# the Waybar network module. Wi-Fi, hidden networks and passwords must be
# reachable without a terminal; the advanced editor covers the rest.
[ -x "$network" ] || fail "$network is not executable"
dash -n "$network" || fail "kaadzos-network does not parse as POSIX sh"
if grep -Eq '^[[:space:]]*eval[[:space:]]' "$network"; then
  fail "kaadzos-network must not use eval"
fi
[ -f "$network_desktop" ] || fail "$network_desktop is missing"
grep -qx '^Exec=kaadzos-network$' "$network_desktop" \
  || fail "network desktop entry must run kaadzos-network"
for needle in 'nmcli device wifi connect' 'nmcli -m multiline' \
              'nmcli radio wifi' 'nm-connection-editor' 'hidden yes' \
              '--hide-column=1' 'installer'; do
  grep -Fq -- "$needle" "$network" \
    || fail "kaadzos-network is missing: $needle"
done
count=$(grep -c '^bindsym \$mod+n exec kaadzos-network$' "$sway" || true)
[ "$count" -eq 1 ] || fail "Sway config needs exactly one \$mod+n network binding"
grep -Fq 'bindsym \$mod+n exec kaadzos-network' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the network binding"
for needle in '"on-click": "kaadzos-network"' \
              '"on-click-right": "kaadzos-network status"' \
              '"tooltip-format-wifi"'; do
  grep -Fq -- "$needle" "$waybar" || fail "Waybar network module is missing: $needle"
  grep -Fq -- "$needle" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate: $needle"
done
grep -Fq 'kaadzos-network installer' "$install_cli" \
  || fail "kaadzos-install must offer the graphical network preflight"
for package in nm-connection-editor wdisplays; do
  grep -qx -- "$package" "$packages" \
    || fail "base.list.chroot is missing: $package"
done
grep -q 'have wdisplays' "$settings" \
  || fail "kaadzos-settings must probe wdisplays for Display"
grep -q 'have kaadzos-network' "$settings" \
  || fail "kaadzos-settings must route Network to kaadzos-network"
grep -q 'exec kaadzos-network' "$control" \
  || fail "kaadzos-control must route Network to kaadzos-network"
# The Wi-Fi front end is our own GTK 3 window, like the Settings window.
network_gui="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-network-gui.py"
bluetooth_gui="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-bluetooth-gui.py"
for file in "$network_gui" "$bluetooth_gui"; do
  [ -r "$file" ] || fail "$file is missing"
  [ -x "$file" ] || fail "$file is not executable"
  python3 - "$file" <<'PY' || fail "$(basename "$file") does not parse as Python"
import ast, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    ast.parse(handle.read(), sys.argv[1])
PY
done
grep -Fq 'kaadzos-network-gui.py' "$network" \
  || fail "kaadzos-network must open the GTK Wi-Fi window"
grep -Fq 'kaadzos-bluetooth-gui.py' "$helper" \
  || fail "kaadzos-bluetooth must open the GTK Bluetooth page"
grep -Fq 'blueman-manager' "$bluetooth_gui" \
  || fail "the Bluetooth page must keep Blueman as the Advanced fallback"
if grep -Eq '^[[:space:]]*bluetoothctl[[:space:]]' "$bluetooth_gui"; then
  fail "the Bluetooth page must not call bluetoothctl without a timeout"
fi
grep -q 'virtualbox' "$sway_session" \
  || fail "kaadzos-sway-session must detect VirtualBox for the software renderer"
grep -qx 'apt=network-manager-openvpn network-manager-openvpn-gnome network-manager-openconnect network-manager-openconnect-gnome wireguard-tools network-manager-applet' \
  "$root/packs/network.pack" \
  || fail "network pack must use network-manager-applet without claiming the base editor"
if grep -q 'network-manager-gnome' "$root/packs/network.pack"; then
  fail "network pack must not use the transitional network-manager-gnome"
fi
for marker in KAADZOS_NETWORK_OK KAADZOS_NETWORK_MISSING; do
  grep -q "$marker" "$session_ready" \
    || fail "kaadzos-session-ready must emit $marker"
  grep -q "$marker" "$root/ci/test-boot.sh" \
    || fail "the live boot gate must handle $marker"
  grep -q "$marker" "$root/ci/test-install.sh" \
    || fail "the installed boot gate must handle $marker"
done
grep -q 'command -v wdisplays' "$session_ready" \
  || fail "the settings readiness check must verify the display GUI"

# Settings: one helper, one launcher and one free Sway binding. It must write
# user overrides through config.d rather than editing the generated config.
[ -x "$settings" ] || fail "$settings is not executable"
dash -n "$settings" || fail "kaadzos-settings does not parse as POSIX sh"
[ -f "$settings_desktop" ] || fail "$settings_desktop is missing"
grep -qx '^Exec=kaadzos-settings$' "$settings_desktop" \
  || fail "settings desktop entry must run kaadzos-settings"
count=$(grep -c '^bindsym \$mod+comma exec kaadzos-settings$' "$sway" || true)
[ "$count" -eq 1 ] || fail "Sway config needs exactly one \$mod+comma settings binding"
grep -Fq 'bindsym \$mod+comma exec kaadzos-settings' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the settings binding"
grep -q 'sway_dir/20-keyboard.conf' "$settings" \
  || fail "kaadzos-settings must persist the keyboard override in config.d"
grep -q 'kaadzos-file-action' "$settings" \
  || fail "kaadzos-settings must delegate wallpaper handling"
grep -q 'KAADZOS_SETTINGS_OK' "$session_ready" \
  || fail "kaadzos-session-ready must emit KAADZOS_SETTINGS_OK"
grep -q 'KAADZOS_SETTINGS_MISSING' "$session_ready" \
  || fail "kaadzos-session-ready must emit KAADZOS_SETTINGS_MISSING"
grep -Fq 'include ~/.config/sway/config.d/*.conf' "$session_ready" \
  || fail "kaadzos-session-ready must assert the config.d include"

# Settings and the Control Centre are real GTK 3 windows, not zenity chains.
# One Python application carries both windows, and each page row runs the same
# helper subcommand a terminal uses, so the image needs no new package.
[ -r "$gui_py" ] || fail "$gui_py is missing"
python3 - "$gui_py" <<'PY' || fail "kaadzos-gui.py does not parse as Python"
import ast, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    ast.parse(handle.read(), sys.argv[1])
PY
for needle in 'kaadzos-gui.py' '--page'; do
  grep -Fq -- "$needle" "$settings" \
    || fail "kaadzos-settings does not open the window: $needle"
  grep -Fq -- "$needle" "$control" \
    || fail "kaadzos-control does not open the window: $needle"
done
for needle in 'kaadzos-gui.py' '"kind": "slider"' '"kind": "switch"' \
              'Gtk.HeaderBar' 'Inter Tight' 'accent'; do
  grep -Fq -- "$needle" "$gui_py" \
    || fail "the window is missing: $needle"
done
if grep -Eq 'zenity --(list|scale|entry|info|question|file-selection)' \
    "$settings" "$control"; then
  fail "settings and control must not build zenity dialogs"
fi
for needle in 'for_window [app_id="kaadzos-settings"]' \
              'for_window [app_id="kaadzos-control"]'; do
  grep -Fq -- "$needle" "$sway" \
    || fail "the Sway config must float the app window: $needle"
  grep -Fq -- "$needle" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate: $needle"
done
grep -Fq 'GLib.set_prgname' "$gui_py" \
  || fail "the window must set its Wayland app_id"

# Packages: one base helper, one desktop entry, one Sway binding, one Waybar
# module and the Settings row. Synaptic itself stays in the admin pack.
[ -x "$packages_cli" ] || fail "$packages_cli is not executable"
dash -n "$packages_cli" || fail "kaadzos-packages does not parse as POSIX sh"
if grep -Eq '^[[:space:]]*eval[[:space:]]' "$packages_cli"; then
  fail "kaadzos-packages must not use eval"
fi
[ -f "$packages_desktop" ] || fail "$packages_desktop is missing"
grep -qx '^Exec=kaadzos-packages$' "$packages_desktop" \
  || fail "packages desktop entry must run kaadzos-packages"
count=$(grep -c '^bindsym \$mod+Shift+p exec kaadzos-packages$' "$sway" || true)
[ "$count" -eq 1 ] || fail "Sway config needs exactly one \$mod+Shift+p packages binding"
grep -Fq 'bindsym \$mod+Shift+p exec kaadzos-packages' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the packages binding"
grep -q '"custom/packages"' "$waybar" || fail "Waybar config is missing custom/packages"
grep -q '"custom/packages"' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate custom/packages"
grep -q '"on-click": "kaadzos-packages"' "$waybar" \
  || fail "Waybar packages module is not wired to kaadzos-packages"
grep -q '#custom-packages' "$style" || fail "Waybar style is missing #custom-packages"
grep -q '#custom-packages' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate #custom-packages"
grep -Fq '"Packages", "Software and optional packs"' "$gui_py" \
  || fail "the settings window is missing the Packages page"
grep -Fq 'packages) packages' "$settings" \
  || fail "kaadzos-settings is missing the packages subcommand"
[ -f "$root/packs/admin.pack" ] || fail "packs/admin.pack is missing"
grep -qx 'apt=synaptic pkexec lxpolkit gvfs-backends' "$root/packs/admin.pack" \
  || fail "admin pack must provide Synaptic, pkexec, the polkit agent and gvfs backends"
grep -qx 'lxpolkit' "$root/config/package-lists/base.list.chroot" \
  || fail "base image must provide lxpolkit for the session polkit agent"
grep -Fq "command -v lxpolkit" "$sway" \
  || fail "Sway config must start lxpolkit when it is present"
grep -Fq "command -v lxpolkit" "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the lxpolkit autostart"

# Printing, hardware and network stay optional packs. The control centre and
# settings app expose them through probed entries, and the search knows the
# new settings pages.
for pack in printing hardware network; do
  [ -f "$root/packs/$pack.pack" ] || fail "packs/$pack.pack is missing"
  [ -x "$root/packs/hooks/$pack.sh" ] || fail "packs/hooks/$pack.sh is not executable"
  grep -qx "hook=$pack" "$root/packs/$pack.pack" \
    || fail "$pack pack does not reference its hook"
done
grep -Fq 'Printers: manage' "$gui_py" \
  || fail "the control window is missing the printers entry"
grep -Fq 'Hardware: tools' "$gui_py" \
  || fail "the control window is missing the hardware entry"
grep -Fq 'kaadzos-settings printers' "$control" \
  || fail "control centre must delegate printers to settings"
grep -Fq 'kaadzos-settings hardware' "$control" \
  || fail "control centre must delegate hardware to settings"
grep -Fq '"Printers", "Printers, scanners and queue status"' "$gui_py" \
  || fail "the settings window is missing the Printers page"
grep -Fq '"Hardware", "Disks, firmware, SMART and sensors"' "$gui_py" \
  || fail "the settings window is missing the Hardware page"
grep -Fq 'printers) open_page printers' "$settings" \
  || fail "kaadzos-settings is missing the printers page"
grep -Fq 'hardware) open_page hardware' "$settings" \
  || fail "kaadzos-settings is missing the hardware page"
grep -Fq 'Setting\tPrinters\tprinters' "$search" \
  || fail "kaadzos-search is missing the Printers setting"
grep -Fq 'Setting\tHardware\thardware' "$search" \
  || fail "kaadzos-search is missing the Hardware setting"

# Search: Super+D is the smart search over apps/files/settings/packs and
# Super+Shift+D keeps the plain fuzzel launcher. The helper must not eval
# filenames and must bound its home scan.
[ -x "$search" ] || fail "$search is not executable"
dash -n "$search" || fail "kaadzos-search does not parse as POSIX sh"
if grep -Eq '^[[:space:]]*eval[[:space:]]' "$search"; then
  fail "kaadzos-search must not use eval"
fi
count=$(grep -c '^bindsym \$mod+d exec kaadzos-search$' "$sway" || true)
[ "$count" -eq 1 ] || fail "Sway config needs exactly one \$mod+d search binding"
count=$(grep -c '^bindsym \$mod+Shift+d exec \$launcher$' "$sway" || true)
[ "$count" -eq 1 ] || fail "Sway config needs exactly one \$mod+Shift+d launcher binding"
if grep -q '^bindsym \$mod+d exec \$launcher$' "$sway"; then
  fail "Sway config still binds \$mod+d to the plain launcher"
fi
grep -Fq 'bindsym \$mod+d exec kaadzos-search' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the search binding"
grep -Fq 'bindsym \$mod+Shift+d exec \$launcher' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the plain launcher binding"
for needle in 'fuzzel --dmenu' 'gio launch' 'xdg-open' 'kaadzos list' \
              'kaadzos-settings' 'kaadzos add' 'timeout 2 find'; do
  grep -Fq -- "$needle" "$search" || fail "kaadzos-search is missing: $needle"
done
for excluded in .ssh .gnupg node_modules .git keyrings google-chrome; do
  grep -Fq -- "$excluded" "$search" \
    || fail "kaadzos-search must exclude: $excluded"
done

# Portal/session integration: the portal packages are in base, the Sway config
# exports the Wayland environment to both the private dbus-run-session bus and
# the systemd user manager, and the backend selection is explicit.
for package in xdg-desktop-portal xdg-desktop-portal-gtk xdg-desktop-portal-wlr; do
  grep -qx -- "$package" "$packages" || fail "base.list.chroot is missing: $package"
done
grep -q 'dbus-update-activation-environment WAYLAND_DISPLAY' "$sway" \
  || fail "Sway config must update the session bus activation environment"
grep -Eq 'timeout [0-9]+ dbus-update-activation-environment --systemd WAYLAND_DISPLAY' "$sway" \
  || fail "Sway config must update the systemd user activation environment"
grep -q 'XDG_CURRENT_DESKTOP=sway' "$sway" \
  || fail "Sway activation environment must name the desktop"
grep -Fq 'dbus-update-activation-environment WAYLAND_DISPLAY' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the session bus environment update"
grep -Eq 'timeout [0-9]+ dbus-update-activation-environment --systemd WAYLAND_DISPLAY' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the systemd environment update"

[ -f "$portal_conf" ] || fail "$portal_conf is missing"
grep -qx '\[preferred\]' "$portal_conf" || fail "portals.conf is missing [preferred]"
grep -qx 'default=gtk' "$portal_conf" || fail "portals.conf must default to gtk"
grep -qx 'org.freedesktop.impl.portal.ScreenCast=wlr' "$portal_conf" \
  || fail "portals.conf must use wlr for ScreenCast"
grep -qx 'org.freedesktop.impl.portal.Screenshot=wlr' "$portal_conf" \
  || fail "portals.conf must use wlr for Screenshot"

grep -Eq 'timeout [0-9]+ gdbus call' "$session_ready" \
  || fail "kaadzos-session-ready must bound the portal activation check"
grep -q 'org.freedesktop.portal.Desktop' "$session_ready" \
  || fail "kaadzos-session-ready must assert the portal bus name"

for marker in KAADZOS_LAUNCHER_OK KAADZOS_LAUNCHER_MISSING; do
  grep -q "$marker" "$session_ready" \
    || fail "kaadzos-session-ready must emit $marker"
  grep -q "$marker" "$root/ci/test-boot.sh" \
    || fail "the live boot gate must handle $marker"
  grep -q "$marker" "$root/ci/test-install.sh" \
    || fail "the installed boot gate must handle $marker"
done
grep -q 'kaadzos-control.desktop' "$session_ready" \
  || fail "the launcher check must verify desktop entries"
grep -q 'mimeapps.list' "$session_ready" \
  || fail "the launcher check must verify default MIME applications"

# Updates: unattended-upgrades is part of the base image, the policy is
# security-only, and the periodic apt units are conditioned on an installed
# system so a live session never upgrades itself in RAM.
updates_conf="$root/config/includes.chroot/etc/apt/apt.conf.d"
updates_units="$root/config/includes.chroot/etc/systemd/system"
grep -qx 'unattended-upgrades' "$packages" \
  || fail "base.list.chroot is missing: unattended-upgrades"
for file in \
  "$updates_conf/20auto-upgrades" \
  "$updates_conf/52kaadzos-unattended-upgrades" \
  "$updates_units/apt-daily.service.d/kaadzos-installed-only.conf" \
  "$updates_units/apt-daily-upgrade.service.d/kaadzos-installed-only.conf" \
  "$updates_units/unattended-upgrades.service.d/kaadzos-installed-only.conf"; do
  [ -f "$file" ] || fail "updates configuration is missing: $file"
done
grep -q 'APT::Periodic::Update-Package-Lists "1"' "$updates_conf/20auto-upgrades" \
  || fail "20auto-upgrades must enable the periodic package lists"
grep -q 'APT::Periodic::Unattended-Upgrade "1"' "$updates_conf/20auto-upgrades" \
  || fail "20auto-upgrades must enable unattended upgrades"
grep -q '#clear Unattended-Upgrade::Origins-Pattern' \
  "$updates_conf/52kaadzos-unattended-upgrades" \
  || fail "the update policy must clear the stock origins"
grep -q 'label=Debian-Security' "$updates_conf/52kaadzos-unattended-upgrades" \
  || fail "the update policy must be security-only"
grep -q 'APT::Periodic::Update-Package-Lists "1"' \
  "$updates_conf/52kaadzos-unattended-upgrades" \
  || fail "the update policy must arm the periodic jobs for the archive package"
grep -q 'APT::Periodic::Unattended-Upgrade "1"' \
  "$updates_conf/52kaadzos-unattended-upgrades" \
  || fail "the update policy must arm unattended upgrades for the archive package"
for unit in apt-daily apt-daily-upgrade unattended-upgrades; do
  grep -qx 'ConditionPathExists=/etc/kaadzos/installed' \
    "$updates_units/$unit.service.d/kaadzos-installed-only.conf" \
    || fail "$unit must be restricted to an installed system"
done
grep -q 'trixie-security' \
  "$root/config/includes.chroot/usr/local/bin/kaadzos-install-finalize" \
  || fail "kaadzos-install-finalize must ensure the Debian security suite"
# Thunar: translucent flat-black GTK 3 surfaces (0.85 like foot), hairlines,
# the accent on the selected row and a thin scrollbar. Selectors use Thunar's
# own classes so other GTK apps stay solid.
thunarcss="$root/config/includes.chroot/etc/skel/.config/gtk-3.0/gtk.css"
for needle in 'window.thunar' 'ThunarMainWindow' 'rgba(0, 0, 0, 0.85)' \
              'rgba(10, 10, 10, 0.85)' '@theme_selected_bg_color' \
              'scrollbar slider' '-gtk-icon-effect: dim'; do
  grep -Fq -- "$needle" "$thunarcss" \
    || fail "the Thunar stylesheet is missing: $needle"
  grep -Fq -- "$needle" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate the Thunar style: $needle"
done
if grep -Fq 'ThunarMainWindow' "$root/config/includes.chroot/etc/skel/.config/gtk-4.0/gtk.css"; then
  fail "the Thunar style belongs in gtk-3.0 only"
fi

for marker in KAADZOS_UPDATES_OK KAADZOS_UPDATES_MISSING; do
  grep -q "$marker" "$session_ready" \
    || fail "kaadzos-session-ready must emit $marker"
  grep -q "$marker" "$root/ci/test-boot.sh" \
    || fail "the live boot gate must handle $marker"
  grep -q "$marker" "$root/ci/test-install.sh" \
    || fail "the installed boot gate must handle $marker"
done

# Accent colour and the desktop click. The accent rules live in a marker block
# that kaadzos-accent rewrites, and the pointer binding is installed at runtime
# by the watcher only, so a --whole-window click can never swallow a click
# inside an application.
accent="$root/config/includes.chroot/usr/local/bin/kaadzos-accent"
desktop="$root/config/includes.chroot/usr/local/bin/kaadzos-desktop"
wall_svg="$root/config/includes.chroot/usr/share/backgrounds/kaadzos/wallpaper.svg"
for script in "$accent" "$desktop"; do
  [ -x "$script" ] || fail "$script is not executable"
  dash -n "$script" || fail "$(basename "$script") does not parse as POSIX sh"
done
for colour in white green yellow orange blue; do
  grep -q "^    $colour)" "$accent" || fail "kaadzos-accent is missing: $colour"
done
grep -Fq 'kaadzos-accent-begin' "$style" \
  || fail "Waybar style is missing the accent block"
grep -Fq 'kaadzos-accent-end' "$style" \
  || fail "Waybar style is missing the accent end marker"
grep -Fq 'kaadzos-accent-begin' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the accent block"
grep -Fq '"kind": "accent"' "$gui_py" \
  || fail "the window is missing the accent row"
grep -Fq 'accent) accent' "$settings" \
  || fail "kaadzos-settings is missing the accent subcommand"
grep -Fq 'Accent colour' "$gui_py" \
  || fail "the control centre is missing the accent page"
grep -Fq 'accent) accent_picker' "$control" \
  || fail "kaadzos-control is missing the accent subcommand"
grep -Fq 'accent-set) accent_set' "$control" \
  || fail "kaadzos-control is missing the accent swatch action"

# One plain black wallpaper field, and neither generator draws decoration.
if grep -Eq '<path|<circle' "$wall_svg"; then
  fail "the wallpaper must stay plain black"
fi
grep -Fq '<rect width="1920" height="1080" fill="#000000"/>' "$wall_svg" \
  || fail "the wallpaper must be a single true-black field"
if grep -Eq 'polyline\(wall|disc\(wall' "$root/theme/render-artwork.py"; then
  fail "theme/render-artwork.py still decorates the wallpaper"
fi

# Desktop click: the Sway config starts the watcher and never binds a pointer
# button itself, so the binding exists only while the workspace is empty.
if grep -Eq '^bindsym .*button[1-9]' "$sway"; then
  fail "the Sway config must not bind a pointer button"
fi
grep -Fqx 'exec /usr/local/bin/kaadzos-desktop watch' "$sway" \
  || fail "the Sway config must start the desktop watcher"
grep -Fq 'exec /usr/local/bin/kaadzos-desktop watch' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the desktop watcher"
grep -Fq 'bindsym --whole-window button1 exec kaadzos-desktop menu' "$desktop" \
  || fail "kaadzos-desktop must own the pointer binding"
grep -Fq '"focused"' "$desktop" \
  || fail "kaadzos-desktop must read the focused node from the Sway tree"

# Installer: the Calamares surface follows the website's editorial language:
# true black, square corners, hairline borders, a white primary action and
# muted sidebar steps. The QSS is generated and committed, so check both the
# rendered file and the generator block that produces it.
qss="$cal_brand/stylesheet.qss"
branding="$cal_brand/branding.desc"
for file in "$qss" "$branding" "$cal_brand/logo.png" "$cal_brand/welcome.png" \
            "$cal_brand/slide.png" "$cal_brand/slide-install.png"; do
  [ -f "$file" ] || fail "installer asset is missing: $file"
done
if grep -Eq 'border-radius:[[:space:]]*[1-9]' "$qss"; then
  fail "the Calamares QSS must not use rounded corners"
fi
qss_source=$(sed -n '/stylesheet.qss.*<<QSS/,/^QSS$/p' "$root/theme/generate.sh")
if printf '%s\n' "$qss_source" | grep -Eq 'border-radius:[[:space:]]*[1-9]'; then
  fail "theme/generate.sh must keep the Calamares QSS square"
fi
for needle in 'border-radius: 0;' 'QPushButton:default {' \
              'QCheckBox:checked, QRadioButton:checked {' \
              'QTreeView::item:selected, QTableView::item:selected,' \
              'QScrollBar::handle:vertical, QScrollBar::handle:horizontal {' \
              'QAbstractItemView' 'QHeaderView::section' 'QMenu {'; do
  grep -Fq -- "$needle" "$qss" || fail "the Calamares QSS is missing: $needle"
  printf '%s\n' "$qss_source" | grep -Fq -- "$needle" \
    || fail "theme/generate.sh does not generate: $needle"
done
for pair in \
  'SidebarBackground:[[:space:]]+"#000000"' \
  'SidebarText:[[:space:]]+"#8a8a8a"' \
  'SidebarTextCurrent:[[:space:]]+"#000000"' \
  'SidebarBackgroundCurrent:[[:space:]]+"#ffffff"'; do
  grep -Eq "^[[:space:]]*$pair\$" "$branding" \
    || fail "the Calamares sidebar style is missing: $pair"
done
for pair in \
  'SidebarBackground:        "${KAADZ_BG}"' \
  'SidebarText:              "${KAADZ_FG_MUTED}"' \
  'SidebarTextCurrent:       "${KAADZ_URGENT_FG}"' \
  'SidebarBackgroundCurrent: "${KAADZ_ACCENT}"'; do
  grep -Fq -- "$pair" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate the sidebar style: $pair"
done
amoled_hook="$root/config/hooks/live/0510-calamares-amoled.hook.chroot"
sh -n "$amoled_hook" || fail "the Calamares AMOLED hook has a syntax error"
for needle in '#2980b9' '#505050' '#777777' '#2e2e2e' \
              'be 02 00 00 00 41 56 4d 89 c6' \
              'be 03 00 00 00 41 56 4d 89 c6' \
              'be 05 00 00 00 48 89 df' \
              'be 06 00 00 00 48 89 df' \
              'be 78 00 00 00 4c 89 ef' \
              'be ff 00 00 00 4c 89 ef'; do
  grep -Fq -- "$needle" "$amoled_hook" \
    || fail "the Calamares AMOLED hook is missing: $needle"
done
grep -qx 'Icon=/etc/calamares/branding/kaadzos/logo.png' "$install_desktop" \
  || fail "the installer launcher does not use the KaadzOS mark"
cmp -s "$cal_brand/welcome.png" "$installer_shots/installer-welcome.png" \
  || fail "the website installer welcome preview is stale"
cmp -s "$cal_brand/slide-install.png" "$installer_shots/installer-slide.png" \
  || fail "the website installer slide preview is stale"

# Desktop elements and the first-login welcome. The dock and the desktop clock
# are a second Waybar instance with its own config and stylesheet, so they add
# no package and reuse the bar's exclusive zone. The bar gains an app button
# that opens the same fuzzel menu.
dock_json="$root/config/includes.chroot/etc/skel/.config/waybar/dock.json"
dock_css="$root/config/includes.chroot/etc/skel/.config/waybar/dock.css"
dock_launcher="$root/config/includes.chroot/usr/local/bin/kaadzos-dock"
icons_wrapper="$root/config/includes.chroot/usr/local/bin/kaadzos-desktop-app"
icons_py="$root/config/includes.chroot/usr/local/libexec/kaadzos/desktop-icons.py"
welcome="$root/config/includes.chroot/usr/local/bin/kaadzos-welcome"
[ -x "$welcome" ] || fail "$welcome is not executable"
dash -n "$welcome" || fail "kaadzos-welcome does not parse as POSIX sh"
[ -f "$dock_json" ] || fail "the dock config is missing"
[ -f "$dock_css" ] || fail "the dock stylesheet is missing"
python3 -m json.tool "$dock_json" >/dev/null \
  || fail "the dock config does not parse as JSON"

# Bar app button: first on the left, opens the app menu, accent on hover only.
grep -Fq '"modules-left": ["custom/apps", "sway/workspaces", "sway/mode"]' "$waybar" \
  || fail "the bar app button must sit first on the left"
grep -Fq '"modules-left": ["custom/apps", "sway/workspaces", "sway/mode"]' \
  "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the bar app button first"
for needle in '"custom/apps"' '"on-click": "kaadzos-desktop menu"'; do
  grep -Fq -- "$needle" "$waybar" || fail "Waybar config is missing: $needle"
  grep -Fq -- "$needle" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate: $needle"
done
grep -Fq '#custom-apps' "$style" || fail "Waybar style is missing #custom-apps"
grep -Fq '#custom-apps:hover' "$style" \
  || fail "the app button must take the accent on hover"
grep -Fq '#custom-apps:hover' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the app button hover"
grep -Fq '#custom-apps:hover' "$accent" \
  || fail "kaadzos-accent must rewrite the app button hover"
grep -q 'write_dock "\$ap_hex"' "$accent" \
  || fail "kaadzos-accent must update the dock stylesheet"
grep -q 'swaymsg reload' "$accent" \
  || fail "kaadzos-accent must reload Sway to restart the dock bar"
grep -q 'bar mode hide dock' "$accent" \
  || fail "kaadzos-accent must keep the dock hidden after the accent change"

# The dock itself: bottom edge, five applications, and the desktop clock in
# the same bar. Waybar owns the exclusive zone, so the dock reserves its strip.
for needle in '"position": "bottom"' '"ipc": true' '"height": 44' \
              '"custom/terminal"' \
              '"custom/files"' '"custom/browser"' '"custom/settings"' \
              '"custom/control"' '"clock"'; do
  grep -Fq -- "$needle" "$dock_json" || fail "the dock config is missing: $needle"
  grep -Fq -- "$needle" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate: $needle"
done
for command in foot thunar epiphany kaadzos-settings kaadzos-control; do
  grep -Fq "\"on-click\": \"$command\"" "$dock_json" \
    || fail "the dock does not launch: $command"
done
grep -Fq '"on-click": "kaadzos-desktop menu"' "$dock_json" \
  || fail "the dock clock must open the app menu"
# Only the bottom dock hides itself; the top bar stays always visible so the
# workspaces and status never disappear. Sway owns the dock as its own bar
# block, so its hide mode really hides it while a window is focused and shows
# it again while Super is held. Both bars are translucent.
if grep -Fq '"mode"' "$waybar"; then
  fail "the top bar must stay visible; only the dock hides"
fi
grep -Fqx 'bar {' "$sway" \
  || fail "the Sway config must own the dock as a bar block"
for needle in 'id dock' 'swaybar_command /usr/local/bin/kaadzos-dock' \
              'mode hide' 'hidden_state hide' 'modifier Mod4' \
              'position bottom'; do
  grep -Fq -- "$needle" "$sway" \
    || fail "the Sway dock bar is missing: $needle"
  grep -Fq -- "$needle" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate the dock bar: $needle"
done
if grep -Eq '^exec .*waybar -c' "$sway"; then
  fail "the Sway config must not start the dock with a separate exec line"
fi
if grep -Fq 'waybar -c "\$HOME/.config/waybar/dock.json"' "$sway"; then
  fail "the Sway config still starts the dock outside the bar block"
fi
[ -x "$dock_launcher" ] || fail "kaadzos-dock is missing or not executable"
dash -n "$dock_launcher" || fail "kaadzos-dock does not parse as POSIX sh"
for needle in 'waybar -c' 'dock.json' 'dock.css' '"$@"'; do
  grep -Fq -- "$needle" "$dock_launcher" \
    || fail "kaadzos-dock is missing: $needle"
done
for sheet in "$style" "$root/config/includes.chroot/etc/skel/.config/waybar/dock.css"; do
  grep -Fq 'background: rgba(5, 5, 5, 0.75);' "$sheet" \
    || fail "$(basename "$sheet") must use a translucent dark background"
done
grep -Fq 'background: rgba(5, 5, 5, 0.75);' "$root/theme/generate.sh" \
  || fail "theme/generate.sh must generate translucent bar backgrounds"
# One clock only. The dock keeps the date and time on its right; the top bar
# carries the workspaces and the session modules.
if grep -q '"modules-center": \["clock"\]' "$waybar"; then
  fail "the top bar must not carry a clock; the dock clock is the only one"
fi
if grep -q '"modules-center": \["clock"\]' "$root/theme/generate.sh"; then
  fail "theme/generate.sh still generates a top-bar clock"
fi
count=$(grep -c '"modules-right": \["clock"\]' "$dock_json" || true)
[ "$count" -eq 1 ] || fail "the dock must keep the clock on its right side"
count=$(grep -c '"modules-right": \["clock"\]' "$root/theme/generate.sh" || true)
[ "$count" -eq 1 ] || fail "theme/generate.sh must generate one dock clock"
grep -Fq 'kaadzos-accent-begin' "$dock_css" \
  || fail "the dock stylesheet is missing the accent block"
grep -Fq '#custom-terminal:hover' "$dock_css" \
  || fail "the dock must take the accent on hover"
grep -Fq '#custom-terminal:hover' "$accent" \
  || fail "kaadzos-accent must rewrite the dock accent block"
grep -Fq 'write_dock' "$accent" \
  || fail "kaadzos-accent must write the dock stylesheet"

# Sway starts the dock bar and the welcome helper, and the welcome window
# floats instead of tiling.
grep -Fq 'swaybar_command /usr/local/bin/kaadzos-dock' "$sway" \
  || fail "the Sway config must start the dock bar"
grep -Fqx 'exec /usr/local/bin/kaadzos-welcome' "$sway" \
  || fail "the Sway config must start the welcome helper"
for needle in 'swaybar_command /usr/local/bin/kaadzos-dock' \
              'exec /usr/local/bin/kaadzos-welcome'; do
  grep -Fq -- "$needle" "$root/theme/generate.sh" \
    || fail "theme/generate.sh does not generate: $needle"
done
count=$(grep -c 'for_window \[title="Welcome to KaadzOS"\] floating enable' "$sway" || true)
[ "$count" -eq 1 ] \
  || fail "the Sway config needs exactly one welcome window rule"
grep -Fq 'for_window [title="Welcome to KaadzOS"] floating enable' \
  "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the welcome window rule"
grep -q 'Welcome to KaadzOS' "$welcome" || fail "the welcome title is missing"
grep -q 'welcome-seen.conf' "$welcome" || fail "the welcome seen marker is missing"
grep -q '/etc/kaadzos/installed' "$welcome" \
  || fail "the welcome must be limited to an installed system"

# Both helpers are part of the launcher probe, and the desktop elements emit
# their own session marker for the live and installed gates.
grep -q 'kaadzos-welcome' "$session_ready" \
  || fail "kaadzos-session-ready must check kaadzos-welcome"
grep -q 'pgrep -c -x waybar' "$session_ready" \
  || fail "kaadzos-session-ready must count the two bars"
for marker in KAADZOS_DESKTOP_DOCK_OK KAADZOS_DESKTOP_DOCK_MISSING; do
  grep -q "$marker" "$session_ready" \
    || fail "kaadzos-session-ready must emit $marker"
  grep -q "$marker" "$root/ci/test-boot.sh" \
    || fail "the live boot gate must handle $marker"
  grep -q "$marker" "$root/ci/test-install.sh" \
    || fail "the installed boot gate must handle $marker"
done

# Desktop shortcut icons: a small GTK 3 + gtk-layer-shell client on the bottom
# layer. It must reserve no space and keep input to its tiles, so a window
# covers it and the wallpaper click still opens the menu.
[ -x "$icons_wrapper" ] || fail "$icons_wrapper is not executable"
dash -n "$icons_wrapper" || fail "kaadzos-desktop-app does not parse as POSIX sh"
[ -r "$icons_py" ] || fail "$icons_py is missing"
python3 - "$icons_py" <<'PY' || fail "desktop-icons.py does not parse as Python"
import ast, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    ast.parse(handle.read(), sys.argv[1])
PY
for needle in 'GtkLayerShell.Layer.BOTTOM' 'Edge.LEFT' 'Edge.TOP' \
              'KeyboardMode.NONE' '"kaadzos-desktop-icons"' \
              '("foot",)' '("thunar",)' '("epiphany",)' \
              'kaadzos/theme.conf'; do
  grep -Fq -- "$needle" "$icons_py" || fail "desktop-icons.py is missing: $needle"
done
if grep -Fq 'auto_exclusive_zone' "$icons_py"; then
  fail "the desktop icons must reserve no space"
fi
if grep -Fq 'GtkLayerShell.Layer.TOP' "$icons_py"; then
  fail "the desktop icons must stay on the bottom layer"
fi
for package in python3-gi gir1.2-gtk-3.0 gir1.2-gtklayershell-0.1; do
  grep -qx -- "$package" "$packages" \
    || fail "base.list.chroot is missing: $package"
done
count=$(grep -c '^exec /usr/local/bin/kaadzos-desktop-app$' "$sway" || true)
[ "$count" -eq 1 ] || fail "Sway config needs exactly one desktop-icons autostart"
grep -Fqx 'exec /usr/local/bin/kaadzos-desktop-app' "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the desktop-icons autostart"
for marker in KAADZOS_DESKTOP_ICONS_OK KAADZOS_DESKTOP_ICONS_MISSING; do
  grep -q "$marker" "$session_ready" \
    || fail "kaadzos-session-ready must emit $marker"
  grep -q "$marker" "$root/ci/test-boot.sh" \
    || fail "the live boot gate must handle $marker"
  grep -q "$marker" "$root/ci/test-install.sh" \
    || fail "the installed boot gate must handle $marker"
done
if grep -q 'kaadzos-desktop-app restart' "$accent"; then
  :
else
  fail "kaadzos-accent must restart the desktop icons"
fi

# Minimal desktop piece 6: one accent colour reaches the analog clock, the
# popup, the lock screen, the borders, the notifications and the boot/login
# art. The wallpaper grid keeps the seven shipped images and a file picker.
wall_dir="$root/config/includes.chroot/usr/share/backgrounds/kaadzos"
lock_sh="$root/config/includes.chroot/usr/local/bin/kaadzos-lock"
lock_py="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-lock-image.py"
osd_sh="$root/config/includes.chroot/usr/local/bin/kaadzos-osd"
osd_py="$root/config/includes.chroot/usr/local/libexec/kaadzos/kaadzos-osd.py"
mako_conf="$root/config/includes.chroot/etc/skel/.config/mako/config"
foot_conf="$root/config/includes.chroot/etc/skel/.config/foot/foot.ini"
swaylock_conf="$root/config/includes.chroot/etc/skel/.config/swaylock/config"
ply_script="$root/config/includes.chroot/usr/share/plymouth/themes/kaadzos/kaadzos.script"
wallpaper_desktop="$root/config/includes.chroot/usr/share/applications/kaadzos-wallpaper.desktop"
credits_file="$root/config/includes.chroot/usr/share/doc/kaadzos-desktop/wallpaper-credits.md"

for script in "$lock_sh" "$osd_sh"; do
  [ -x "$script" ] || fail "$(basename "$script") is not executable"
  dash -n "$script" || fail "$(basename "$script") does not parse as POSIX sh"
done
for file in "$lock_py" "$osd_py" "$mako_conf" "$foot_conf" \
            "$swaylock_conf" "$ply_script" "$wallpaper_desktop" \
            "$credits_file"; do
  [ -f "$file" ] || fail "piece 6 file is missing: $file"
done
for file in "$lock_py" "$osd_py"; do
  python3 - "$file" <<'PY' || fail "a piece 6 Python helper does not parse"
import ast, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    ast.parse(handle.read(), sys.argv[1])
PY
done

# The clock and the popup never take a click.
grep -Fq 'cairo.Region(cairo.RectangleInt(0, 0, 0, 0))' "$icons_py" \
  || fail "the analog clock must set an empty input region"
grep -Fq 'RectangleInt(0, 0, 0, 0)' "$osd_py" \
  || fail "the popup must set an empty input region"
grep -Fq 'build_clock' "$icons_py" || fail "the clock window is missing"
grep -Fq 'strftime("%a %d %b")' "$icons_py" \
  || fail "the clock must print a lowercase day-month date"
grep -Fq 'CLOCK_DIAMETER' "$icons_py" || fail "the clock size is missing"

# Sway: fuji default, the lock wrapper, the faint unfocused edge and the
# wallpaper shortcut.
grep -Fq 'wallpapers/04-fuji.png fill' "$sway" \
  || fail "Sway must use the fuji wallpaper by default"
# Clipboard history: one watcher at login and Super+Shift+V to pick;
# Super+V must stay the split command.
grep -Fqx 'exec /usr/local/bin/kaadzos-clipboard watch' "$sway" \
  || fail "Sway must start the clipboard watcher"
grep -Fqx 'bindsym $mod+Shift+v exec kaadzos-clipboard pick' "$sway" \
  || fail "Sway must bind Super+Shift+V to the clipboard history"
grep -Fqx 'bindsym $mod+v splitv' "$sway" \
  || fail "Super+V must stay the split binding"
grep -Fqx 'exec /usr/local/bin/kaadzos-clipboard watch' \
  "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the clipboard watcher"
grep -Fq 'bindsym \$mod+Shift+v exec kaadzos-clipboard pick' \
  "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the clipboard binding"
# Updates: the Sway config starts the login and daily check, and the helper
# exists and parses.
grep -Fqx 'exec /usr/local/bin/kaadzos-update daemon' "$sway" \
  || fail "Sway must start the update checker"
grep -Fq 'exec /usr/local/bin/kaadzos-update daemon' \
  "$root/theme/generate.sh" \
  || fail "theme/generate.sh does not generate the update checker"
[ -x "$root/config/includes.chroot/usr/local/bin/kaadzos-update" ] \
  || fail "kaadzos-update is missing or not executable"
grep -Fqx 'set $lock /usr/local/bin/kaadzos-lock' "$sway" \
  || fail "Sway must use the lock wrapper"
# No white accent frame around tiled apps. Tiled windows have no border; only
# floating windows keep a 1px grey hairline (KAADZ_BORDER #292929).
grep -Fqx 'default_border none' "$sway" \
  || fail "tiled windows must have no border"
grep -Fqx 'default_floating_border pixel 1' "$sway" \
  || fail "floating windows must keep a 1px border"
grep -Eq '^client\.focused[[:space:]]+#ffffff #0a0a0a #ffffff #292929 #292929' "$sway" \
  || fail "the focused window border must be the grey hairline, not the accent"
grep -Eq '^client\.unfocused[[:space:]]+#000000 #000000 #8a8a8a #292929 #292929' "$sway" \
  || fail "the unfocused border must be the grey hairline"
for needle in 'default_border none' 'default_floating_border pixel 1' \
              'client.focused          ${KAADZ_ACCENT} ${KAADZ_SURFACE} ${KAADZ_FG} ${KAADZ_BORDER} ${KAADZ_BORDER}'; do
  grep -Fq -- "$needle" "$root/theme/generate.sh" \
    || fail "theme/generate.sh must generate: $needle"
done
count=$(grep -c 'bindsym \$mod+Shift+w exec kaadzos-settings wallpapers' "$sway" || true)
[ "$count" -eq 1 ] || fail "Sway needs one Super+Shift+W wallpaper binding"

grep -Fq 'bindsym \$mod+Shift+w exec kaadzos-settings wallpapers' \
  "$root/theme/generate.sh" || fail "theme/generate.sh is missing Super+Shift+W"
grep -Fq 'set \$lock /usr/local/bin/kaadzos-lock' "$root/theme/generate.sh" \
  || fail "theme/generate.sh is missing the lock wrapper"

# The wallpaper grid keeps the seven names, the desktop entry, the file picker
# and the credits.
for name in 01-orbital 02-alley 03-leaves 04-fuji 05-lamp 06-train 07-city; do
  grep -Fq "$name.png" "$gui_py" || fail "the wallpaper grid is missing $name.png"
done
grep -Fq 'wallpaper-grid' "$gui_py" || fail "the appearance grid is missing"
grep -Fq 'on_wallpaper' "$gui_py" || fail "the choose-file wallpaper action was lost"
grep -qx 'Exec=kaadzos-settings wallpapers' "$wallpaper_desktop" \
  || fail "the Wallpaper menu entry is wrong"
for credit in parco-chan andrew-neel clay-banks eric-stoynov andre-benz \
              andrew-schultz; do
  grep -Fq "$credit" "$credits_file" || fail "the wallpaper credits miss $credit"
done
grep -Fq 'Original KaadzOS artwork' "$credits_file" \
  || fail "the orbital credit is missing"

# Mako: black card, accent edge marker and rounded corners. The task asks for
# a left edge; mako can only draw a full border, so the limitation is recorded.
grep -Fqx 'background-color=#000000' "$mako_conf" || fail "mako must be black"
grep -Fqx 'border-color=#ffffff' "$mako_conf" \
  || fail "mako needs an accent border marker"
grep -Fqx 'border-radius=12' "$mako_conf" \
  || fail "mako cards must be rounded"
grep -Fq 'kaadzos-accent-begin' "$mako_conf" \
  || fail "mako needs the accent marker block"
grep -Fq 'write_mako' "$accent" || fail "kaadzos-accent must rewrite mako"
grep -Fq 'makoctl reload' "$accent" || fail "kaadzos-accent must reload mako"

# Lock: plain swaylock with a dimmed cached copy, accent focus edge and black
# card. The choice is documented because swaylock has no clock here.
grep -Fqx 'alpha=0.9' "$foot_conf" || fail "foot must use a 0.9 background"
grep -Fqx 'daemonize' "$swaylock_conf" || fail "swaylock config is missing"
grep -Fq 'scaling=fill' "$swaylock_conf" \
  || fail "swaylock needs a scaling mode"
grep -Fq 'source=' "$lock_sh" \
  || fail "the lock must fall back to the raw wallpaper"
grep -Fq 'kaadzos-accent-begin' "$swaylock_conf" \
  || fail "swaylock needs the accent marker block"
grep -Fq 'ring-color=ffffff' "$swaylock_conf" \
  || fail "swaylock needs the accent focus ring"
grep -Fq 'kaadzos-lock' "$control" || fail "control lock must use the wrapper"
grep -Fq 'kaadzos-lock prep' "$sway" \
  || fail "Sway must prepare the dimmed lock wallpaper"
grep -Fq 'lock-wallpaper.png' "$lock_py" || fail "the lock cache path is missing"
grep -Fq 'paint_with_alpha' "$lock_py" || fail "the lock helper must dim the image"
grep -Fq 'write_swaylock' "$accent" || fail "kaadzos-accent must rewrite swaylock"

# Volume and brightness call the popup, both from keys and from the sliders.
for needle in 'kaadzos-osd' 'osd volume' 'osd brightness'; do
  grep -Fq -- "$needle" "$control" || fail "control is missing: $needle"
done
grep -Fq 'XF86AudioRaiseVolume exec kaadzos-control volume-up' "$sway" \
  || fail "the media keys must go through the popup"
grep -Eq 'on-scroll-up.*kaadzos-control brightness-up' "$waybar" \
  || fail "the bar brightness scroll must show the popup"

# Boot and login: mark plus one thin line. The wordmark is small and the same
# white line is the only decoration.
grep -Fq 'line.png' "$ply_script" || fail "the boot splash needs the line"
grep -Fq 'KAADZOS' "$root/config/includes.chroot/usr/local/bin/kaadzos-install-finalize" \
  || fail "the login wordmark must be KAADZOS"
grep -Fq 'mark' "$gui_py" || fail "the About window must use the mark"

for package in python3-gi-cairo python3-cairo; do
  grep -qx -- "$package" "$packages" \
    || fail "base.list.chroot is missing: $package"
done

[ "$failed" -eq 0 ] || exit 1
echo "desktop configuration is valid"
