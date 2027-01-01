#!/usr/bin/env bash
# Generate every themed config from theme/palette into config/includes.chroot.
# Run from the repo root:  sh theme/generate.sh
# Re-run after editing theme/palette to propagate colours everywhere.
set -Eeuo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(cd "$here/.." && pwd)
# shellcheck source=palette
. "$here/palette"

chroot="$root/config/includes.chroot"
sys="$chroot/etc"                                # system-wide configs (GTK)
cfg="$chroot/etc/skel/.config"                    # per-user configs (copied to $HOME)
wall_dir="$chroot/usr/share/backgrounds/kaadzos"
# Path as it appears inside the running guest (never a build-machine path).
wall_guest="/usr/share/backgrounds/kaadzos"
cal_brand="$chroot/etc/calamares/branding/kaadzos"

mkdir -p \
  "$cfg/sway" "$cfg/waybar" "$cfg/foot" "$cfg/fuzzel" "$cfg/mako" \
  "$cfg/swaylock" "$cfg/qt6ct" "$cfg/gtk-3.0" "$cfg/gtk-4.0" \
  "$sys/qt6ct/colors" \
  "$sys/gtk-3.0" "$sys/gtk-4.0" "$sys/systemd/system" \
  "$wall_dir" "$cal_brand" "$chroot/usr/local/share/kaadzos" \
  "$chroot/usr/share/plymouth/themes/kaadzos"

# foot/swaylock want RRGGBB without a leading '#'; the rest want '#RRGGBB'.
strip() { printf '%s' "${1#\#}"; }

# ------------------------------------------------------------------- wallpaper
# One plain true-black field with no decoration, matched by
# theme/render-artwork.py: the desktop, the greeter and the installer share the
# same empty background.
cat > "$wall_dir/wallpaper.svg" <<SVG
<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" width="1920" height="1080" viewBox="0 0 1920 1080">
  <rect width="1920" height="1080" fill="${KAADZ_BG}"/>
</svg>
SVG

# ------------------------------------------------------------------------ sway
cat > "$cfg/sway/config" <<SWAY
# KaadzOS Sway configuration (generated from theme/palette).
set \$mod Mod4
set \$term foot
set \$launcher fuzzel
set \$lock /usr/local/bin/kaadzos-lock
set \$browser xdg-open

font pango:${KAADZ_FONT_UI} ${KAADZ_FONT_SIZE}

# Wallpaper + idle behaviour. The mountain photo is the default, and the
# current wallpaper is also dimmed for the lock screen by kaadzos-lock prep.
output * bg ${wall_guest}/wallpapers/04-fuji.png fill
exec swayidle -w timeout 600 'kaadzos-lock' lock 'kaadzos-lock' before-sleep 'kaadzos-lock'

# Input
input type:keyboard {
    xkb_layout us
}
input type:touchpad {
    tap enabled
    natural_scroll enabled
}

# Appearance
# Tiled windows have no frame: the white accent border is gone. Floating
# windows keep one thin grey hairline, never the accent, so a floating dialog
# still reads against a wallpaper.
client.focused          ${KAADZ_ACCENT} ${KAADZ_SURFACE} ${KAADZ_FG} ${KAADZ_BORDER} ${KAADZ_BORDER}
client.focused_inactive ${KAADZ_BG_ALT} ${KAADZ_BG_ALT} ${KAADZ_FG_MUTED} ${KAADZ_BORDER} ${KAADZ_BORDER}
client.unfocused        ${KAADZ_BG} ${KAADZ_BG} ${KAADZ_FG_MUTED} ${KAADZ_BORDER} ${KAADZ_BORDER}
client.urgent           ${KAADZ_URGENT} ${KAADZ_URGENT} ${KAADZ_URGENT_FG} ${KAADZ_URGENT} ${KAADZ_URGENT}
client.placeholder      ${KAADZ_BG} ${KAADZ_BG} ${KAADZ_FG} ${KAADZ_BORDER} ${KAADZ_BORDER}
default_border none
default_floating_border pixel 1
gaps inner 6
gaps outer 2
smart_gaps on

# The welcome terminal floats centred so the wallpaper stays visible. It is a
# live-session affordance only; installed systems boot straight to Waybar.
for_window [app_id="foot" title="KaadzOS Terminal"] floating enable, resize set 1100 690, move position center
# The first-login welcome is a plain floating dialog: centred, dismissable and
# never fullscreen.
for_window [title="Welcome to KaadzOS"] floating enable, resize set 640 480, move position center
# Settings and the Control Centre are application windows, so they float at a
# fixed size in the centre instead of tiling. The app_id comes from the GTK
# application's program name (kaadzos-settings and kaadzos-control).
for_window [app_id="kaadzos-settings"] floating enable, resize set 940 660, move position center
for_window [app_id="kaadzos-control"] floating enable, resize set 900 640, move position center
# Calamares runs on Wayland (app_id, sometimes reverse-DNS) or under XWayland
# (class only), so match both. Sway criteria are regex, so a bare "calamares"
# also matches io.calamares.calamares.
for_window [app_id="calamares"] fullscreen enable
for_window [class="calamares"] fullscreen enable

# Portal/session integration. The live and installed wrappers start Sway under
# a private dbus-run-session bus, so update both that bus and the systemd user
# manager with the Wayland variables before anything activates a portal.
exec sh -c 'dbus-update-activation-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP=sway XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=sway XDG_RUNTIME_DIR 2>/dev/null || true'
exec sh -c 'timeout 5 dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP=sway XDG_SESSION_TYPE=wayland XDG_SESSION_DESKTOP=sway XDG_RUNTIME_DIR 2>/dev/null || true'

# Autostart (logs go to /tmp; /run/hostshare only exists in the QEMU boot test)
exec waybar >/tmp/waybar.log 2>&1
exec mako >/tmp/mako.log 2>&1
# Synaptic and the package front end use pkexec; the admin pack supplies the
# lightweight lxpolkit agent, and the guard keeps a base image without it quiet.
exec sh -c 'command -v lxpolkit >/dev/null 2>&1 && exec lxpolkit'
# The optional network pack adds nm-applet; start it when present so the tray
# gets a full network menu. The base Wi-Fi picker works without it.
exec sh -c 'command -v nm-applet >/dev/null 2>&1 && exec nm-applet'
exec sh -c 'if [ ! -e /etc/kaadzos/installed ]; then foot --title "KaadzOS Terminal" /usr/local/bin/kaadzos-welcome-terminal; fi'
# The bar button and Super+I are persistent; this catches the first look at a
# desktop with no icons.
exec sh -c 'if [ ! -e /etc/kaadzos/installed ]; then sleep 8; notify-send -a KaadzOS -u normal "Install KaadzOS" "Click Install in the bar or press Super+I."; fi'
# Left click on the empty desktop opens the app menu (fuzzel). The watcher
# installs that pointer binding only while the focused workspace has no window
# and removes it again as soon as one appears, so a click, drag or selection
# inside an application is never intercepted.
exec /usr/local/bin/kaadzos-desktop watch
# Bottom dock plus the desktop clock: Sway owns this bar, so its hide mode
# really hides the dock while a window is focused and shows it again while
# Super is held. Sway runs swaybar_command as one program name without a
# shell, so /usr/local/bin/kaadzos-dock finds the user's dock.json and
# dock.css and passes Sway's bar id (-b dock) to Waybar's Sway IPC.
bar {
    id dock
    swaybar_command /usr/local/bin/kaadzos-dock
    mode hide
    hidden_state hide
    modifier Mod4
    position bottom
}
# Desktop shortcuts: Terminal, Files and Browser on the left of the empty
# desktop. The GTK layer-shell client draws on the bottom layer, so a window
# covers it, and it reserves no space. Only its tiles take pointer input, so
# the wallpaper click still opens the app menu.
exec /usr/local/bin/kaadzos-desktop-app
# Prepare the dimmed lock-screen copy of the current wallpaper once at login.
# It is harmless when the wallpaper is missing: swaylock falls back to its
# normal image and the card never delays the lock.
# Clipboard history: one watcher keeps the last 50 text clips, so
# Super+Shift+V can show them. It adds no package: wl-clipboard and
# fuzzel are already in the image.
exec /usr/local/bin/kaadzos-clipboard watch
# Updates: a login and daily check for a newer KaadzOS desktop and package
# upgrades. It never asks for a password and never reboots or logs out.
exec /usr/local/bin/kaadzos-update daemon
exec /usr/local/bin/kaadzos-lock prep
# Welcome window: once per user, on an installed system only.
exec /usr/local/bin/kaadzos-welcome
exec /usr/local/bin/kaadzos-sway-keyboard
exec sh /usr/local/bin/kaadzos-session-ready
# Unattended install driver: only fires in the CI VM with the CI Calamares
# configuration and no installed marker.
exec sh -c 'if [ -r /sys/class/dmi/id/product_name ] && [ "\$(cat /sys/class/dmi/id/product_name)" = KAADZOS-CI-INSTALL ] && [ -d /etc/calamares-ci ] && [ ! -e /etc/kaadzos/installed ] && [ ! -e /tmp/kaadzos-ci-install.started ]; then /usr/local/bin/kaadzos-ci-install; fi'

# Launchers / system
bindsym \$mod+Return exec \$term
bindsym \$mod+d exec kaadzos-search
bindsym \$mod+Shift+d exec \$launcher
bindsym \$mod+a exec kaadzos addons
bindsym \$mod+i exec sh -c 'command -v kaadzos-install >/dev/null 2>&1 && kaadzos-install'
# Bluetooth: the Waybar module opens Blueman on click and toggles adapter power
# on right-click; Super+X is the keyboard equivalent.
bindsym \$mod+x exec kaadzos-bluetooth manager
# Network: the bar click and Super+N open the graphical Wi-Fi picker.
bindsym \$mod+n exec kaadzos-network
# Control centre: audio, devices, display, power and session actions.
bindsym \$mod+Shift+s exec kaadzos-control
# Settings: appearance, input, display, network, Bluetooth and the session.
bindsym \$mod+comma exec kaadzos-settings
# Wallpaper grid: the same Appearance page, one key away.
bindsym \$mod+Shift+w exec kaadzos-settings wallpapers
# Clipboard history: pick a clip to copy it back. Super+V stays splitv.
bindsym \$mod+Shift+v exec kaadzos-clipboard pick
# Packages: Synaptic, optional packs and the signed APT archive.
bindsym \$mod+Shift+p exec kaadzos-packages
bindsym \$mod+q kill
bindsym \$mod+Shift+e exec swaynag -t warning -m 'Exit KaadzOS?' -b 'Power off' 'poweroff' -b 'Reboot' 'reboot' -b 'Log out' 'exit'
bindsym \$mod+Shift+x exec \$lock
bindsym \$mod+Shift+c reload
bindsym \$mod+Shift+r exec swaymsg restart

# Focus
bindsym \$mod+h focus left
bindsym \$mod+j focus down
bindsym \$mod+k focus up
bindsym \$mod+l focus right
bindsym \$mod+Left focus left
bindsym \$mod+Down focus down
bindsym \$mod+Up focus up
bindsym \$mod+Right focus right

# Move
bindsym \$mod+Shift+h move left
bindsym \$mod+Shift+j move down
bindsym \$mod+Shift+k move up
bindsym \$mod+Shift+l move right

# Layout
bindsym \$mod+b splith
bindsym \$mod+v splitv
bindsym \$mod+s layout stacking
bindsym \$mod+w layout tabbed
bindsym \$mod+e layout toggle split
bindsym \$mod+f fullscreen
bindsym \$mod+Shift+space floating toggle
bindsym \$mod+space focus mode_toggle

# Workspaces
bindsym \$mod+1 workspace number 1
bindsym \$mod+2 workspace number 2
bindsym \$mod+3 workspace number 3
bindsym \$mod+4 workspace number 4
bindsym \$mod+5 workspace number 5
bindsym \$mod+6 workspace number 6
bindsym \$mod+7 workspace number 7
bindsym \$mod+8 workspace number 8
bindsym \$mod+9 workspace number 9
bindsym \$mod+0 workspace number 10
bindsym \$mod+Shift+1 move container to workspace number 1
bindsym \$mod+Shift+2 move container to workspace number 2
bindsym \$mod+Shift+3 move container to workspace number 3
bindsym \$mod+Shift+4 move container to workspace number 4
bindsym \$mod+Shift+5 move container to workspace number 5
bindsym \$mod+Shift+6 move container to workspace number 6
bindsym \$mod+Shift+7 move container to workspace number 7
bindsym \$mod+Shift+8 move container to workspace number 8
bindsym \$mod+Shift+9 move container to workspace number 9
bindsym \$mod+Shift+0 move container to workspace number 10
bindsym \$mod+Tab workspace next
bindsym \$mod+Shift+Tab workspace prev

# Screenshots
bindsym Print exec kaadzos-screenshot full
bindsym Shift+Print exec kaadzos-screenshot region
# Recording is a toggle: the helper starts or stops wf-recorder and saves MP4s
# in ~/Videos.
bindsym \$mod+Print exec kaadzos-record

# Media keys
bindsym XF86AudioRaiseVolume exec kaadzos-control volume-up
bindsym XF86AudioLowerVolume exec kaadzos-control volume-down
bindsym XF86AudioMute exec kaadzos-control audio-mute
bindsym XF86MonBrightnessUp exec kaadzos-control brightness-up
bindsym XF86MonBrightnessDown exec kaadzos-control brightness-down

# Resize mode
mode "resize" {
    bindsym h resize shrink width 20 px
    bindsym j resize grow height 20 px
    bindsym k resize shrink height 20 px
    bindsym l resize grow width 20 px
    bindsym Return mode "default"
    bindsym Escape mode "default"
}
bindsym \$mod+r mode "resize"

# Per-user overrides. KaadzOS settings writes .conf files here; only that
# suffix is loaded so README and editor backups stay inert.
include ~/.config/sway/config.d/*.conf
SWAY

# ---------------------------------------------------------------------- waybar
mkdir -p "$cfg/waybar"
cat > "$cfg/waybar/config" <<WBAR
{
    "layer": "top",
    "position": "top",
    "height": 34,
    "spacing": 0,
    "modules-left": ["custom/apps", "sway/workspaces", "sway/mode"],
    "modules-right": ["custom/install", "custom/packages", "custom/control", "network", "bluetooth", "backlight", "power-profiles-daemon", "pulseaudio", "idle_inhibitor", "battery", "tray"],
    "sway/workspaces": {
        "format": "{name}",
        "all-outputs": true,
        "persistent-workspaces": { "1": [], "2": [], "3": [], "4": [], "5": [] }
    },
    "sway/mode": { "format": " {} " },
    "custom/apps": {
        "format": "{}",
        "exec": "printf 'Apps'",
        "tooltip": true,
        "tooltip-format": "App menu\\nTerminal, files, settings and every application",
        "on-click": "kaadzos-desktop menu"
    },
    "custom/install": {
        "format": "{}",
        "exec": "test -e /etc/kaadzos/installed || printf ' Install '",
        "hide-empty-text": true,
        "interval": 5,
        "on-click": "kaadzos-install",
        "tooltip": true,
        "tooltip-format": "Install KaadzOS to disk"
    },
    "custom/packages": {
        "exec": "printf '\\\\357\\\\221\\\\246'",
        "format": "{}",
        "tooltip": true,
        "tooltip-format": "Packages\nSoftware, packs and Synaptic",
        "on-click": "kaadzos-packages"
    },
    "custom/control": {
        "exec": "printf '\\\\357\\\\200\\\\223'",
        "format": "{}",
        "tooltip": true,
        "tooltip-format": "Control Centre\nAudio, devices, display and session",
        "on-click": "kaadzos-control"
    },
    "network": {
        "format-wifi": "\uf1eb {essid}",
        "format-ethernet": "\uf1e6 {ifname}",
        "format-disconnected": "\uf127 offline",
        "tooltip-format": "{ifname}\n{ipaddr}/{cidr}\nClick to manage networks",
        "tooltip-format-wifi": "{essid}\n{ipaddr}/{cidr}\nClick to manage Wi-Fi",
        "tooltip-format-disconnected": "Offline\nClick to connect to Wi-Fi",
        "on-click": "kaadzos-network",
        "on-click-right": "kaadzos-network status"
    },
    "bluetooth": {
        "format": "{icon}",
        "format-connected": "{icon} {device_alias}",
        "format-connected-battery": "{icon} {device_alias} {device_battery_percentage}%",
        "format-icons": {
            "default": "\uf293",
            "on": "\uf293",
            "off": "\uf294",
            "connected": "\uf293",
            "no-controller": "\uf294",
            "disabled": "\uf294"
        },
        "max-length": 30,
        "tooltip": true,
        "tooltip-format": "Bluetooth: {status}",
        "tooltip-format-off": "Bluetooth is off\nRight-click to power on",
        "tooltip-format-on": "Bluetooth is on\nLeft-click to manage devices",
        "tooltip-format-connected": "{controller_alias}\n{device_enumerate}",
        "tooltip-format-no-controller": "No Bluetooth adapter found",
        "tooltip-format-enumerate-connected": "{device_alias}  {device_address}",
        "on-click": "kaadzos-bluetooth manager",
        "on-click-right": "kaadzos-bluetooth toggle"
    },
    "pulseaudio": {
        "format": "{icon} {volume}%",
        "format-muted": "\uf026 muted",
        "format-icons": ["\uf026", "\uf027", "\uf028"],
        "on-click": "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle",
        "on-click-right": "pavucontrol || foot -T Volume -e wpctl status"
    },
    "backlight": {
        "format": "\uf185 {percent}%",
        "tooltip": true,
        "tooltip-format": "Backlight: {percent}%",
        "on-scroll-up": "kaadzos-control brightness-up",
        "on-scroll-down": "kaadzos-control brightness-down"
    },
    "power-profiles-daemon": {
        "format": "{icon}",
        "tooltip": true,
        "tooltip-format": "Power profile: {profile}\nDriver: {driver}",
        "format-icons": {
            "performance": "\uf0e7",
            "balanced": "\uf24e",
            "power-saver": "\uf06c"
        },
        "on-click": "kaadzos-control power-profile"
    },
    "idle_inhibitor": {
        "format": "{icon}",
        "format-icons": {
            "activated": "\uf06e",
            "deactivated": "\uf070"
        },
        "tooltip-format-activated": "Idle inhibition is on",
        "tooltip-format-deactivated": "Idle inhibition is off"
    },
    "battery": {
        "states": { "good": 80, "warning": 30, "critical": 15 },
        "format": "{icon} {capacity}%",
        "format-charging": "\uf0e7 {capacity}%",
        "format-icons": ["\uf244", "\uf243", "\uf242", "\uf241", "\uf240"],
        "tooltip-format": "{timeTo} remaining",
        "on-click": "kaadzos-control power"
    },
    "tray": { "icon-size": 18, "spacing": 8 }
}
WBAR

cat > "$cfg/waybar/style.css" <<WCSS
/* KaadzOS Waybar (generated from theme/palette). */
* {
    border: none;
    border-radius: 0;
    font-family: "${KAADZ_FONT_UI}", "FontAwesome", "${KAADZ_FONT_FALLBACK}";
    font-size: ${KAADZ_FONT_SIZE}px;
    min-height: 0;
}
/* Semi-transparent dark so the wallpaper shows through (Sway has no blur). */
window#waybar {
    background: rgba(5, 5, 5, 0.75);
    color: ${KAADZ_FG};
    border-bottom: 2px solid ${KAADZ_BORDER};
}
#workspaces button {
    padding: 0 10px;
    color: ${KAADZ_FG_MUTED};
    background: transparent;
}
#workspaces button.urgent { color: ${KAADZ_URGENT}; }
#mode {
    background: ${KAADZ_ACCENT_ALT};
    color: ${KAADZ_URGENT_FG};
    padding: 0 10px;
}
#custom-install {
    padding: 0 12px;
    margin: 0 4px;
    border-radius: 6px;
    font-weight: 600;
}
#clock, #network, #bluetooth, #backlight, #power-profiles-daemon,
#pulseaudio, #idle_inhibitor, #battery, #custom-packages, #custom-control, #tray {
    padding: 0 12px;
    color: ${KAADZ_FG_ALT};
}
#clock { color: ${KAADZ_FG}; font-weight: 600; }
#custom-apps {
    padding: 0 14px;
    color: ${KAADZ_FG};
    font-weight: 600;
}
#custom-packages, #custom-control { color: ${KAADZ_FG}; }
#power-profiles-daemon.performance { color: ${KAADZ_WARNING}; }
#power-profiles-daemon.power-saver { color: ${KAADZ_FG_MUTED}; }
#bluetooth.connected { color: ${KAADZ_FG}; }
#bluetooth.discovering { color: ${KAADZ_FG}; }
#bluetooth.off, #bluetooth.no-controller, #bluetooth.disabled { color: ${KAADZ_FG_MUTED}; }
#battery.warning { color: ${KAADZ_WARNING}; }
#battery.critical { color: ${KAADZ_URGENT}; }
#network.disconnected { color: ${KAADZ_FG_MUTED}; }

/* The accent rules sit last, inside a marker block that kaadzos-accent
   rewrites in the user's copy, so one colour choice repaints the bar without
   touching the rest of this stylesheet. */
/* kaadzos-accent-begin: rewritten by kaadzos-accent */
#workspaces button.focused,
#workspaces button.current,
#workspaces button.visible {
    color: ${KAADZ_ACCENT};
    border-bottom: 2px solid ${KAADZ_ACCENT};
}
#custom-install {
    background: ${KAADZ_ACCENT};
    color: ${KAADZ_BG};
}
#idle_inhibitor.activated { color: ${KAADZ_ACCENT}; }
#bluetooth.discovering { border-bottom: 2px solid ${KAADZ_ACCENT}; }
#custom-apps:hover {
    color: ${KAADZ_ACCENT};
    border-bottom: 2px solid ${KAADZ_ACCENT};
}
/* kaadzos-accent-end */
WCSS

# ------------------------------------------------------------------------ dock
# A second Waybar instance is the bottom dock. It reuses the bar's theming and
# its exclusive zone, so the dock reserves its own strip: it cannot overlap the
# top bar (the opposite edge) and it never covers a window. The clock on the
# right is the desktop clock; a left click opens the same app menu as the
# wallpaper.
cat > "$cfg/waybar/dock.json" <<DOCK
{
    "layer": "top",
    "position": "bottom",
    "ipc": true,
    "height": 44,
    "spacing": 0,
    "modules-left": [],
    "modules-center": ["custom/terminal", "custom/files", "custom/browser", "custom/settings", "custom/control"],
    "modules-right": ["clock"],
    "custom/terminal": {
        "format": "\\uf120  {}",
        "exec": "printf 'Terminal'",
        "tooltip": true,
        "tooltip-format": "Terminal\\nSuper + Enter",
        "on-click": "foot"
    },
    "custom/files": {
        "format": "\\uf07b  {}",
        "exec": "printf 'Files'",
        "tooltip": true,
        "tooltip-format": "Files\\nHome folder in Thunar",
        "on-click": "thunar"
    },
    "custom/browser": {
        "format": "\\uf0ac  {}",
        "exec": "printf 'Browser'",
        "tooltip": true,
        "tooltip-format": "Browser\\nGNOME Web",
        "on-click": "epiphany"
    },
    "custom/settings": {
        "format": "\\uf013  {}",
        "exec": "printf 'Settings'",
        "tooltip": true,
        "tooltip-format": "Settings\\nSuper + comma",
        "on-click": "kaadzos-settings"
    },
    "custom/control": {
        "format": "\\uf1de  {}",
        "exec": "printf 'Control'",
        "tooltip": true,
        "tooltip-format": "Control Centre\\nSuper + Shift + S",
        "on-click": "kaadzos-control"
    },
    "clock": {
        "format": "{:%a %d %b  %H:%M}",
        "tooltip": true,
        "tooltip-format": "App menu\\nClick to open Applications",
        "on-click": "kaadzos-desktop menu"
    }
}
DOCK

cat > "$cfg/waybar/dock.css" <<DOCKCSS
/* KaadzOS dock (generated from theme/palette). */
* {
    border: none;
    border-radius: 0;
    font-family: "${KAADZ_FONT_UI}", "FontAwesome", "${KAADZ_FONT_FALLBACK}";
    font-size: ${KAADZ_FONT_SIZE}px;
    min-height: 0;
}
/* Semi-transparent dark so the wallpaper shows through (Sway has no blur). */
window#waybar {
    background: rgba(5, 5, 5, 0.75);
    color: ${KAADZ_FG};
    border-top: 2px solid ${KAADZ_BORDER};
}
#custom-terminal, #custom-files, #custom-browser, #custom-settings,
#custom-control {
    padding: 0 16px;
    margin: 6px 4px;
    border-radius: 6px;
    color: ${KAADZ_FG};
}
#clock {
    padding: 0 16px;
    color: ${KAADZ_FG};
    font-weight: 600;
}
/* The accent rules sit last, inside a marker block that kaadzos-accent
   rewrites in the user's copy. */
/* kaadzos-accent-begin: rewritten by kaadzos-accent */
#custom-terminal:hover,
#custom-files:hover,
#custom-browser:hover,
#custom-settings:hover,
#custom-control:hover,
#clock:hover {
    color: ${KAADZ_ACCENT};
    border-bottom: 2px solid ${KAADZ_ACCENT};
}
/* kaadzos-accent-end */
DOCKCSS

# ------------------------------------------------------------------------ foot
cat > "$cfg/foot/foot.ini" <<FOOT
[main]
font=${KAADZ_FONT_MONO}:size=${KAADZ_FONT_SIZE_TERM}
pad=12x10

[colors]
# Translucent so the dark wallpaper shows through; plain Sway has no blur, so
# 0.9 keeps the text readable.
alpha=0.9
foreground=$(strip "$KAADZ_FG")
background=$(strip "$KAADZ_BG")
regular0=$(strip "$KAADZ_BORDER")
regular1=$(strip "$KAADZ_RED")
regular2=$(strip "$KAADZ_GREEN")
regular3=$(strip "$KAADZ_YELLOW")
regular4=$(strip "$KAADZ_ACCENT")
regular5=$(strip "$KAADZ_PURPLE")
regular6=$(strip "$KAADZ_TEAL")
regular7=$(strip "$KAADZ_FG_ALT")
bright0=$(strip "$KAADZ_FG_MUTED")
bright1=$(strip "$KAADZ_ORANGE")
bright2=$(strip "$KAADZ_GREEN")
bright3=$(strip "$KAADZ_WARNING")
bright4=$(strip "$KAADZ_SKY")
bright5=$(strip "$KAADZ_PINK")
bright6=$(strip "$KAADZ_TEAL")
bright7=$(strip "$KAADZ_FG")

[cursor]
style=beam
blink=yes
FOOT

# ---------------------------------------------------------------------- fuzzel
cat > "$cfg/fuzzel/fuzzel.ini" <<FUZ
[main]
font=${KAADZ_FONT_UI}:size=${KAADZ_FONT_SIZE}
lines=10
width=44
pad=16x14
icon-theme=Adwaita
[colors]
background=$(strip "$KAADZ_SURFACE")ee
text=$(strip "$KAADZ_FG")ff
prompt=$(strip "$KAADZ_ACCENT")ff
placeholder=$(strip "$KAADZ_FG_MUTED")ff
input=$(strip "$KAADZ_FG")ff
match=$(strip "$KAADZ_ACCENT")ff
selection=$(strip "$KAADZ_OVERLAY")ee
selection-text=$(strip "$KAADZ_FG")ff
selection-match=$(strip "$KAADZ_ACCENT")ff
border=$(strip "$KAADZ_BORDER")ff
[border]
width=2
radius=10
FUZ

# ----------------------------------------------------------------------- mako
cat > "$cfg/mako/config" <<MAKO
# KaadzOS notifications (generated from theme/palette).
font=${KAADZ_FONT_UI} ${KAADZ_FONT_SIZE}
background-color=${KAADZ_BG}
text-color=${KAADZ_FG}
border-color=${KAADZ_ACCENT}
progress-color=over ${KAADZ_ACCENT}
border-size=2
border-radius=12
padding=12
margin=8
width=340
height=110
icons=1
max-visible=5
default-timeout=6000
# kaadzos-accent-begin: rewritten by kaadzos-accent
border-color=${KAADZ_ACCENT}
progress-color=over ${KAADZ_ACCENT}
# kaadzos-accent-end
[urgency=low]
border-color=${KAADZ_BORDER}
[urgency=high]
border-color=${KAADZ_URGENT}
default-timeout=0
MAKO

# ------------------------------------------------------------------- swaylock
cat > "$cfg/swaylock/config" <<LOCK
# KaadzOS lock screen (generated from theme/palette).
daemonize
show-failed-attempts
ignore-empty-password
font=${KAADZ_FONT_UI} ${KAADZ_FONT_SIZE}
# Plain swaylock has no clock. kaadzos-lock passes the dimmed current
# wallpaper with -i; without a cached copy it passes the raw wallpaper, and
# without any wallpaper this stays a black card. No fixed image here, so a
# missing default can never stop the lock.
scaling=fill
color=$(strip "$KAADZ_BG")
inside-color=$(strip "$KAADZ_BG")ee
inside-clear-color=$(strip "$KAADZ_BG")ee
inside-ver-color=$(strip "$KAADZ_BG")ee
inside-wrong-color=$(strip "$KAADZ_URGENT")cc
text-color=$(strip "$KAADZ_FG")
text-ver-color=$(strip "$KAADZ_FG")
text-clear-color=$(strip "$KAADZ_FG")
text-wrong-color=$(strip "$KAADZ_URGENT_FG")
bs-hl-color=$(strip "$KAADZ_URGENT")
ring-clear-color=$(strip "$KAADZ_INFO")
ring-wrong-color=$(strip "$KAADZ_URGENT")
# kaadzos-accent-begin: rewritten by kaadzos-accent
key-hl-color=$(strip "$KAADZ_ACCENT")
ring-color=$(strip "$KAADZ_ACCENT")
ring-ver-color=$(strip "$KAADZ_ACCENT")
line-color=$(strip "$KAADZ_ACCENT")
# kaadzos-accent-end
LOCK

# ----------------------------------------------------------------- fontconfig
# Generic families resolve to the OS faces, so unstyled apps (girara,
# portal dialogs, ...) also speak Inter Tight / JetBrains Mono.
mkdir -p "$chroot/etc/fonts"
cat > "$chroot/etc/fonts/local.conf" <<FCONF
<?xml version="1.0"?>
<!DOCTYPE fontconfig SYSTEM "fonts.dtd">
<fontconfig>
  <!-- KaadzOS: the UI face and the terminal face answer generic requests. -->
  <match target="pattern">
    <test qual="any" name="family"><string>sans-serif</string></test>
    <edit name="family" mode="prepend" binding="strong"><string>${KAADZ_FONT_UI}</string></edit>
  </match>
  <match target="pattern">
    <test qual="any" name="family"><string>monospace</string></test>
    <edit name="family" mode="prepend" binding="strong"><string>${KAADZ_FONT_MONO}</string></edit>
  </match>
</fontconfig>
FCONF

# ----------------------------------------------------------------------- GTK
for ver in 3.0 4.0; do
cat > "$sys/gtk-$ver/settings.ini" <<GTK
[Settings]
gtk-theme-name=Adwaita
gtk-icon-theme-name=Adwaita
gtk-font-name=${KAADZ_FONT_UI} ${KAADZ_FONT_SIZE}
gtk-cursor-theme-name=Breeze_Snow
gtk-cursor-theme-size=24
gtk-application-prefer-dark-theme=1
gtk-decoration-layout=menu
GTK

# Adwaita still ships a blue accent and selection colour. User CSS loads after
# the theme, so these definitions turn GTK3 and GTK4/libadwaita surfaces back
# into the website's black/white/grey palette without replacing the theme.
cat > "$cfg/gtk-$ver/gtk.css" <<GTKCSS
/* KaadzOS AMOLED GTK overrides (generated from theme/palette). */
@define-color theme_bg_color ${KAADZ_BG};
@define-color theme_fg_color ${KAADZ_FG};
@define-color theme_base_color ${KAADZ_SURFACE};
@define-color theme_text_color ${KAADZ_FG};
@define-color theme_selected_bg_color ${KAADZ_ACCENT};
@define-color theme_selected_fg_color ${KAADZ_URGENT_FG};
@define-color backdrop_selected_bg_color ${KAADZ_BORDER};
@define-color backdrop_selected_fg_color ${KAADZ_FG};
@define-color insensitive_bg_color ${KAADZ_BG_ALT};
@define-color insensitive_fg_color ${KAADZ_FG_MUTED};
@define-color borders ${KAADZ_BORDER};
@define-color unfocused_borders ${KAADZ_BORDER};
@define-color link_color ${KAADZ_FG};
@define-color visited_link_color ${KAADZ_FG_ALT};
@define-color warning_color ${KAADZ_WARNING};
@define-color error_color ${KAADZ_URGENT};
@define-color success_color ${KAADZ_SUCCESS};
@define-color accent_color ${KAADZ_ACCENT};
@define-color accent_bg_color ${KAADZ_ACCENT};
@define-color accent_fg_color ${KAADZ_URGENT_FG};
@define-color destructive_color ${KAADZ_URGENT};
@define-color destructive_bg_color ${KAADZ_URGENT};
@define-color destructive_fg_color ${KAADZ_URGENT_FG};
@define-color window_bg_color ${KAADZ_BG};
@define-color window_fg_color ${KAADZ_FG};
@define-color view_bg_color ${KAADZ_SURFACE};
@define-color view_fg_color ${KAADZ_FG};
@define-color headerbar_bg_color ${KAADZ_BG_ALT};
@define-color headerbar_fg_color ${KAADZ_FG};
@define-color headerbar_border_color ${KAADZ_BORDER};
@define-color card_bg_color ${KAADZ_SURFACE};
@define-color card_fg_color ${KAADZ_FG};
@define-color dialog_bg_color ${KAADZ_SURFACE};
@define-color dialog_fg_color ${KAADZ_FG};
@define-color popover_bg_color ${KAADZ_SURFACE};
@define-color popover_fg_color ${KAADZ_FG};
@define-color sidebar_bg_color ${KAADZ_BG_ALT};
@define-color sidebar_fg_color ${KAADZ_FG};
@define-color secondary_sidebar_bg_color ${KAADZ_BG};
@define-color secondary_sidebar_fg_color ${KAADZ_FG_ALT};
@define-color shade_color rgba(255, 255, 255, 0.08);
@define-color scrollbar_outline_color rgba(255, 255, 255, 0.16);

/* Adwaita paints subtle vertical gradients on header bars, buttons and
   toolbars. On a true-black AMOLED surface they read as muddy grey bands, so
   flatten them; the colour definitions above already carry the surfaces. */
headerbar, .titlebar, searchbar, toolbar,
button, combobox arrow, spinbutton {
    background-image: none;
}
GTKCSS
done

# Thunar is GTK 3, so only its stylesheet gets the file-manager restyle. The
# window is translucent over the wallpaper at 0.85 alpha (foot uses 0.9), with
# flat black surfaces, no gradient bands, 1px hairlines, the user's accent on
# the selected row and a thin scrollbar. Selectors cover Thunar's own classes
# plus the generic window/treeview names, so an ignored selector only costs
# translucency, never readability. GTK 3 cannot recolour icon pixbufs; the
# sidebar icons are dimmed to stay monochrome-ish.
cat >> "$cfg/gtk-3.0/gtk.css" <<THUNARCSS

/* Thunar: translucent flat black over the wallpaper (about 0.85, like foot). */
window.thunar,
window#ThunarMainWindow,
.ThunarMainWindow,
ThunarMainWindow {
    background-color: rgba(0, 0, 0, 0.85);
    background-image: none;
    color: ${KAADZ_FG};
}
window.thunar headerbar,
window#ThunarMainWindow headerbar,
.ThunarMainWindow headerbar,
ThunarMainWindow headerbar {
    background-color: rgba(0, 0, 0, 0.85);
    background-image: none;
    border-bottom: 1px solid ${KAADZ_BORDER};
    box-shadow: none;
}
window.thunar toolbar,
window.thunar .toolbar,
window#ThunarMainWindow toolbar,
.ThunarMainWindow toolbar {
    background-color: rgba(0, 0, 0, 0.85);
    background-image: none;
    border-bottom: 1px solid ${KAADZ_BORDER};
    box-shadow: none;
}
window.thunar toolbar button,
window.thunar toolbutton button,
window#ThunarMainWindow toolbar button,
.ThunarMainWindow toolbar button {
    background-color: transparent;
    background-image: none;
    border: 1px solid transparent;
    box-shadow: none;
}
window.thunar toolbar button:hover,
window#ThunarMainWindow toolbar button:hover,
.ThunarMainWindow toolbar button:hover {
    border-color: ${KAADZ_BORDER};
}
window.thunar .sidebar,
window.thunar placessidebar,
window.thunar #sidebar,
window#ThunarMainWindow .sidebar,
.ThunarMainWindow .sidebar,
.ThunarMainWindow placessidebar {
    background-color: rgba(0, 0, 0, 0.85);
    background-image: none;
    border-right: 1px solid ${KAADZ_BORDER};
}
window.thunar .sidebar row,
window.thunar placessidebar row,
window#ThunarMainWindow .sidebar row,
.ThunarMainWindow .sidebar row {
    background-color: transparent;
    border-bottom: 1px solid rgba(41, 41, 41, 0.6);
    padding: 4px 10px;
    min-height: 26px;
}
window.thunar .sidebar row:selected,
window.thunar placessidebar row:selected,
window#ThunarMainWindow .sidebar row:selected,
.ThunarMainWindow .sidebar row:selected {
    background-color: @theme_selected_bg_color;
    color: @theme_selected_fg_color;
}
window.thunar .sidebar image,
window.thunar placessidebar image,
.ThunarMainWindow .sidebar image {
    -gtk-icon-effect: dim;
}
window.thunar .view,
window.thunar treeview.view,
window.thunar iconview,
window#ThunarMainWindow .view,
.ThunarMainWindow .view,
.ThunarMainWindow treeview.view,
.ThunarMainWindow iconview {
    background-color: rgba(10, 10, 10, 0.85);
    background-image: none;
    color: ${KAADZ_FG};
}
window.thunar treeview.view,
window#ThunarMainWindow treeview.view,
.ThunarMainWindow treeview.view {
    padding: 3px 4px;
}
window.thunar treeview.view:selected,
window.thunar iconview:selected,
window#ThunarMainWindow treeview.view:selected,
.ThunarMainWindow treeview.view:selected,
.ThunarMainWindow iconview:selected {
    background-color: @theme_selected_bg_color;
    color: @theme_selected_fg_color;
}
window.thunar treeview.view:hover,
window#ThunarMainWindow treeview.view:hover,
.ThunarMainWindow treeview.view:hover {
    background-color: rgba(255, 255, 255, 0.08);
}
window.thunar separator,
window.thunar paned > separator,
window#ThunarMainWindow separator,
.ThunarMainWindow separator {
    background-color: ${KAADZ_BORDER};
    background-image: none;
    min-width: 1px;
    min-height: 1px;
}
window.thunar scrollbar slider,
window#ThunarMainWindow scrollbar slider,
.ThunarMainWindow scrollbar slider {
    background-color: rgba(255, 255, 255, 0.22);
    border: none;
    min-width: 4px;
    min-height: 4px;
}
window.thunar scrollbar slider:hover,
window#ThunarMainWindow scrollbar slider:hover,
.ThunarMainWindow scrollbar slider:hover {
    background-color: ${KAADZ_ACCENT};
}
window.thunar scrollbar,
window#ThunarMainWindow scrollbar,
.ThunarMainWindow scrollbar {
    background-color: transparent;
    border: none;
}
THUNARCSS

# ---------------------------------------------------------------------- Qt6ct
cat > "$cfg/qt6ct/qt6ct.conf" <<QTC
[Appearance]
color_scheme_path=/etc/qt6ct/colors/KaadzAMOLED.conf
standard_dialogs=gtk3
icon_theme=Adwaita
style=Fusion

[Fonts]
font="${KAADZ_FONT_UI},${KAADZ_FONT_SIZE},-1,0,50,0,0,0,0,0"
fixed="${KAADZ_FONT_MONO},${KAADZ_FONT_SIZE_TERM},-1,0,50,0,0,0,0,0"
QTC

cat > "$sys/qt6ct/colors/KaadzAMOLED.conf" <<QSC
[ColorScheme]
active_colors=#${KAADZ_FG#\#}, #${KAADZ_BG_ALT#\#}, #${KAADZ_SURFACE#\#}, #${KAADZ_FG_ALT#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_FG#\#}, #${KAADZ_FG#\#}, #${KAADZ_FG#\#}, #${KAADZ_BG_ALT#\#}, #${KAADZ_BG#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_ACCENT#\#}, #${KAADZ_URGENT_FG#\#}, #${KAADZ_ACCENT#\#}, #${KAADZ_URGENT#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_FG#\#}, #${KAADZ_BG_ALT#\#}, #${KAADZ_FG_ALT#\#}, #${KAADZ_BG#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_FG#\#}, #${KAADZ_ACCENT_ALT#\#}
disabled_colors=#${KAADZ_FG_MUTED#\#}, #${KAADZ_BG_ALT#\#}, #${KAADZ_SURFACE#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_BG_ALT#\#}, #${KAADZ_BG#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_BG_ALT#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_BG#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_BORDER#\#}
inactive_colors=#${KAADZ_FG_ALT#\#}, #${KAADZ_BG_ALT#\#}, #${KAADZ_SURFACE#\#}, #${KAADZ_FG_ALT#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_FG_ALT#\#}, #${KAADZ_FG_ALT#\#}, #${KAADZ_FG_ALT#\#}, #${KAADZ_BG_ALT#\#}, #${KAADZ_BG#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_ACCENT#\#}, #${KAADZ_URGENT_FG#\#}, #${KAADZ_ACCENT#\#}, #${KAADZ_URGENT#\#}, #${KAADZ_BORDER#\#}, #${KAADZ_FG_ALT#\#}, #${KAADZ_BG_ALT#\#}, #${KAADZ_FG_ALT#\#}, #${KAADZ_BG#\#}, #${KAADZ_FG_MUTED#\#}, #${KAADZ_FG_ALT#\#}, #${KAADZ_ACCENT_ALT#\#}
QSC

# ------------------------------------------------------------------ Calamares
# The image slideshow replaced the QML presentation in 0.3.0; remove a stale
# show.qml from a tree generated by an older version.
rm -f "$cal_brand/show.qml"

cat > "$cal_brand/branding.desc" <<BRAND
# KaadzOS Calamares branding (generated from theme/palette by theme/generate.sh)
---
componentName: kaadzos

welcomeStyleCalamares: false
welcomeExpandingLogo: true
windowExpanding: normal
windowSize: 1000px,650px
windowPlacement: center

strings:
    productName:         "KaadzOS"
    shortProductName:    "KaadzOS"
    version:             "trixie"
    shortVersion:        "trixie"
    versionedName:       "KaadzOS trixie"
    shortVersionedName:  "KaadzOS trixie"
    bootloaderEntryName: "KaadzOS"
    productUrl:          ""
    supportUrl:          ""
    knownIssuesUrl:      ""
    releaseNotesUrl:     ""
    donateUrl:           ""

sidebar: widget
navigation: widget

images:
    productLogo:    "logo.png"
    productIcon:    "logo.png"
    productWelcome: "welcome.png"

slideshow:
    - "slide-install.png"

style:
    SidebarBackground:        "${KAADZ_BG}"
    SidebarText:              "${KAADZ_FG_MUTED}"
    SidebarTextCurrent:       "${KAADZ_URGENT_FG}"
    SidebarBackgroundCurrent: "${KAADZ_ACCENT}"

uploadServer:
    type: "none"
BRAND

cat > "$cal_brand/stylesheet.qss" <<QSS
/* KaadzOS Calamares stylesheet (generated from theme/palette).
   Editorial Qt styling: true black, white type, square corners and hairline
   rules, matching site/style.css. No cards, gradients or coloured chrome. */

QWidget {
    background-color: ${KAADZ_BG};
    color: ${KAADZ_FG};
    /* The whole installer speaks the website's Inter Tight, independent of
       root's Qt configuration; fontconfig supplies DejaVu Sans if needed. */
    font-family: "${KAADZ_FONT_UI}";
    font-size: ${KAADZ_FONT_SIZE}pt;
    selection-background-color: ${KAADZ_ACCENT};
    selection-color: ${KAADZ_URGENT_FG};
}

QMainWindow, QDialog, QMessageBox {
    background-color: ${KAADZ_BG};
    color: ${KAADZ_FG};
}

/* The image slideshow is a plain QLabel with object name "image". Its pixmap
   covers the label, and this background keeps any letterbox area AMOLED on a
   larger screen. */
#image { background-color: ${KAADZ_BG}; }

/* Calamares' manual partition page paints its bar and legend widgets itself.
   Keep a true-black field behind the white selection and the grey fills. */
#partitionBarView, #partitionLabel {
    background-color: ${KAADZ_BG};
    border: none;
}

/* The sidebar reads like the website masthead: black field, muted step labels,
   white current step and one hairline divider. */
#sidebarApp {
    background-color: ${KAADZ_BG};
    border-right: 1px solid ${KAADZ_BORDER};
}

#logoApp {
    background-color: ${KAADZ_BG};
    padding: 18px 16px;
    border-bottom: 1px solid ${KAADZ_BORDER};
}

QPushButton, QToolButton {
    background-color: ${KAADZ_BG};
    color: ${KAADZ_FG};
    border: 1px solid ${KAADZ_BORDER};
    border-radius: 0;
    padding: 10px 22px;
    min-width: 96px;
}

QToolButton { padding: 6px 10px; min-width: 0; }

QPushButton:hover, QToolButton:hover {
    background-color: ${KAADZ_SURFACE};
    border-color: ${KAADZ_ACCENT};
    color: ${KAADZ_FG};
}

QPushButton:default {
    background-color: ${KAADZ_ACCENT};
    border-color: ${KAADZ_ACCENT};
    color: ${KAADZ_URGENT_FG};
    font-weight: 600;
}

QPushButton:default:hover {
    background-color: ${KAADZ_BG};
    color: ${KAADZ_FG};
}

QPushButton:focus, QToolButton:focus {
    border: 2px solid ${KAADZ_ACCENT};
}

QPushButton:pressed, QToolButton:pressed {
    background-color: ${KAADZ_OVERLAY};
    border-color: ${KAADZ_ACCENT};
    color: ${KAADZ_FG};
}

QPushButton:disabled, QToolButton:disabled {
    background-color: ${KAADZ_BG};
    border-color: ${KAADZ_OVERLAY};
    color: ${KAADZ_FG_MUTED};
}

QLineEdit, QSpinBox, QDoubleSpinBox, QComboBox, QTextEdit, QPlainTextEdit {
    background-color: ${KAADZ_BG};
    color: ${KAADZ_FG};
    border: 1px solid ${KAADZ_BORDER};
    border-radius: 0;
    padding: 7px 10px;
    selection-background-color: ${KAADZ_ACCENT};
    selection-color: ${KAADZ_URGENT_FG};
}

QLineEdit:hover, QSpinBox:hover, QDoubleSpinBox:hover, QComboBox:hover,
QTextEdit:hover, QPlainTextEdit:hover {
    border-color: ${KAADZ_ACCENT};
}

QLineEdit:focus, QSpinBox:focus, QDoubleSpinBox:focus, QComboBox:focus,
QTextEdit:focus, QPlainTextEdit:focus {
    border: 2px solid ${KAADZ_ACCENT};
}

QLineEdit:disabled, QSpinBox:disabled, QDoubleSpinBox:disabled, QComboBox:disabled,
QTextEdit:disabled, QPlainTextEdit:disabled {
    border-color: ${KAADZ_OVERLAY};
    color: ${KAADZ_FG_MUTED};
}

QComboBox QAbstractItemView, QAbstractItemView {
    background-color: ${KAADZ_BG};
    color: ${KAADZ_FG};
    border: 1px solid ${KAADZ_BORDER};
    border-radius: 0;
    selection-background-color: ${KAADZ_ACCENT};
    selection-color: ${KAADZ_URGENT_FG};
}

/* Choices use the same white-on-black selection as list rows: a checked
   radio/checkbox row is a white band with black text, and its indicator flips
   to a black square on that band. Hover and focus stay readable without
   changing the layout. */
QCheckBox, QRadioButton {
    background-color: transparent;
    color: ${KAADZ_FG};
    border: 1px solid transparent;
    border-radius: 0;
    padding: 4px 6px;
}

QLabel {
    background-color: transparent;
    color: ${KAADZ_FG};
}

QCheckBox:hover, QRadioButton:hover {
    background-color: ${KAADZ_SURFACE};
    border-color: ${KAADZ_BORDER};
    color: ${KAADZ_FG};
}

QCheckBox:focus, QRadioButton:focus {
    border: 1px solid ${KAADZ_ACCENT};
}

QCheckBox:checked, QRadioButton:checked {
    background-color: ${KAADZ_ACCENT};
    border: 1px solid ${KAADZ_ACCENT};
    color: ${KAADZ_URGENT_FG};
    font-weight: 600;
}

QCheckBox:checked:hover, QRadioButton:checked:hover {
    background-color: ${KAADZ_ACCENT};
    border-color: ${KAADZ_ACCENT};
    color: ${KAADZ_URGENT_FG};
}

QLabel:disabled, QCheckBox:disabled, QRadioButton:disabled {
    color: ${KAADZ_FG_MUTED};
}

QCheckBox:checked:disabled, QRadioButton:checked:disabled {
    background-color: ${KAADZ_BORDER};
    border-color: ${KAADZ_BORDER};
    color: ${KAADZ_FG_MUTED};
}

QCheckBox::indicator, QRadioButton::indicator {
    width: 16px;
    height: 16px;
    border-radius: 0;
}

QCheckBox::indicator:unchecked, QRadioButton::indicator:unchecked {
    background-color: ${KAADZ_BG};
    border: 1px solid ${KAADZ_FG_MUTED};
}

QCheckBox::indicator:unchecked:hover, QRadioButton::indicator:unchecked:hover {
    border: 1px solid ${KAADZ_ACCENT};
}

QCheckBox::indicator:checked, QRadioButton::indicator:checked {
    background-color: ${KAADZ_URGENT_FG};
    border: 1px solid ${KAADZ_URGENT_FG};
}

QCheckBox::indicator:disabled, QRadioButton::indicator:disabled {
    background-color: ${KAADZ_BG};
    border-color: ${KAADZ_OVERLAY};
}

QGroupBox {
    background-color: transparent;
    color: ${KAADZ_FG};
    border: 1px solid ${KAADZ_BORDER};
    border-radius: 0;
    margin-top: 16px;
    padding-top: 16px;
}

QGroupBox::title {
    subcontrol-origin: margin;
    left: 12px;
    padding: 0 6px;
    color: ${KAADZ_FG_ALT};
}

QScrollArea, QScrollArea > QWidget > QWidget {
    background-color: transparent;
    border: none;
}

QProgressBar {
    background-color: ${KAADZ_BG};
    border: 1px solid ${KAADZ_BORDER};
    border-radius: 0;
    text-align: center;
    color: ${KAADZ_FG};
    min-height: 20px;
}

QProgressBar::chunk {
    background-color: ${KAADZ_ACCENT};
    border-radius: 0;
}

QListWidget, QListView, QTreeView, QTableView {
    background-color: ${KAADZ_BG};
    color: ${KAADZ_FG};
    border: 1px solid ${KAADZ_BORDER};
    border-radius: 0;
    alternate-background-color: ${KAADZ_BG_ALT};
    selection-background-color: ${KAADZ_ACCENT};
    selection-color: ${KAADZ_URGENT_FG};
}

QListView:focus, QTreeView:focus, QTableView:focus {
    border: 1px solid ${KAADZ_ACCENT};
}

QTreeView::item, QTableView::item {
    padding: 4px 6px;
}

QComboBox QAbstractItemView::item {
    padding: 6px 8px;
}

/* Row states on every page: hover is a quiet surface step, and the selected
   row (active or not) is the white accent with black text, so the partition
   table never shows a grey row on a grey field. */
QListView::item:hover, QTreeView::item:hover, QTableView::item:hover,
QComboBox QAbstractItemView::item:hover {
    background-color: ${KAADZ_SURFACE};
    color: ${KAADZ_FG};
}

QListView::item:selected, QTreeView::item:selected, QTableView::item:selected,
QComboBox QAbstractItemView::item:selected,
QListView::item:selected:!active, QTreeView::item:selected:!active,
QTableView::item:selected:!active,
QComboBox QAbstractItemView::item:selected:!active {
    background-color: ${KAADZ_ACCENT};
    color: ${KAADZ_URGENT_FG};
}

QListView::item:selected:hover, QTreeView::item:selected:hover,
QTableView::item:selected:hover,
QComboBox QAbstractItemView::item:selected:hover {
    background-color: ${KAADZ_ACCENT};
    color: ${KAADZ_URGENT_FG};
}

QHeaderView::section {
    background-color: ${KAADZ_BG_ALT};
    color: ${KAADZ_FG_ALT};
    border: none;
    border-bottom: 1px solid ${KAADZ_BORDER};
    padding: 6px 8px;
}

QMenuBar {
    background-color: ${KAADZ_BG};
    color: ${KAADZ_FG};
    border-bottom: 1px solid ${KAADZ_BORDER};
}

QMenuBar::item:selected, QMenu::item:selected {
    background-color: ${KAADZ_ACCENT};
    color: ${KAADZ_URGENT_FG};
}

QMenu {
    background-color: ${KAADZ_SURFACE};
    color: ${KAADZ_FG};
    border: 1px solid ${KAADZ_BORDER};
    border-radius: 0;
}

QMenu::separator {
    height: 1px;
    background-color: ${KAADZ_BORDER};
    margin: 4px 8px;
}

QToolTip {
    background-color: ${KAADZ_SURFACE};
    color: ${KAADZ_FG};
    border: 1px solid ${KAADZ_BORDER};
    border-radius: 0;
    padding: 6px 8px;
}

/* Hairline scrollbars mirror site/style.css: black track, grey thumb, white
   on hover and no decorative arrows. */
QScrollBar:vertical, QScrollBar:horizontal {
    background-color: ${KAADZ_BG};
    border: none;
    margin: 0;
}

QScrollBar:vertical { width: 10px; }
QScrollBar:horizontal { height: 10px; }

QScrollBar::handle:vertical, QScrollBar::handle:horizontal {
    background-color: ${KAADZ_FG_MUTED};
    border: 3px solid ${KAADZ_BG};
    border-radius: 0;
}

QScrollBar::handle:vertical { min-height: 24px; }
QScrollBar::handle:horizontal { min-width: 24px; }

QScrollBar::handle:vertical:hover, QScrollBar::handle:horizontal:hover {
    background-color: ${KAADZ_ACCENT};
}

QScrollBar::add-page:vertical, QScrollBar::sub-page:vertical,
QScrollBar::add-page:horizontal, QScrollBar::sub-page:horizontal {
    background-color: ${KAADZ_BG};
}

QScrollBar::add-line:vertical, QScrollBar::sub-line:vertical,
QScrollBar::add-line:horizontal, QScrollBar::sub-line:horizontal {
    background-color: transparent;
    border: none;
    width: 0;
    height: 0;
}

QScrollBar::up-arrow:vertical, QScrollBar::down-arrow:vertical,
QScrollBar::left-arrow:horizontal, QScrollBar::right-arrow:horizontal {
    background-color: transparent;
    border: none;
}
QSS


# ------------------------------------------------------------- virtual console
# A 16-colour palette for the Linux virtual terminals, applied by setvtrgb.
# setvtrgb expects three lines (red, green, blue) of 16 comma-separated values.
hex2rgb() { printf '%d %d %d' "$((16#${1:1:2}))" "$((16#${1:3:2}))" "$((16#${1:5:2}))"; }
{
  for channel in 1 2 3; do
    line=
    for hex in "$KAADZ_BG" "$KAADZ_RED" "$KAADZ_GREEN" "$KAADZ_YELLOW" \
               "$KAADZ_ACCENT" "$KAADZ_PURPLE" "$KAADZ_TEAL" "$KAADZ_FG" \
               "$KAADZ_FG_MUTED" "$KAADZ_ORANGE" "$KAADZ_GREEN" "$KAADZ_WARNING" \
               "$KAADZ_SKY" "$KAADZ_PINK" "$KAADZ_TEAL" "$KAADZ_FG"; do
      line="${line:+$line,}$(hex2rgb "$hex" | cut -d' ' -f"$channel")"
    done
    printf '%s\n' "$line"
  done
} > "$sys/vtrgb"

cat > "$sys/systemd/system/kaadzos-console-colors.service" <<'SVC'
[Unit]
Description=Apply the KaadzOS virtual-console palette
DefaultDependencies=no
After=systemd-vconsole-setup.service
Before=getty.target
ConditionPathExists=/dev/tty0

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/bin/setvtrgb /etc/vtrgb

[Install]
WantedBy=sysinit.target
SVC

# -------------------------------------------------------------------- plymouth
# Script-based bootsplash. The script plugin ships in the core plymouth
# package and the palette logo tile doubles as the splash mark, so the palette
# stays the single source of truth. A chroot hook selects the theme and
# rebuilds the initramfs so the theme assets are packed into the initrd.
ply_dir="$chroot/usr/share/plymouth/themes/kaadzos"
mkdir -p "$ply_dir"

# Palette colours as 0..1 RGB floats for the splash script.
component() {
  d=$(( (16#"${1}" * 10000 + 127) / 255 ))
  [ "$d" -ge 10000 ] && d=10000
  if [ "$d" -eq 10000 ]; then printf '1.0000'; else printf '0.%.4d' "$d"; fi
}
rgbfloat() {
  hex=$(strip "$1")
  printf '%s, %s, %s' \
    "$(component "${hex:0:2}")" "$(component "${hex:2:2}")" "$(component "${hex:4:2}")"
}
splash_bg=$(rgbfloat "$KAADZ_BG")

cat > "$ply_dir/kaadzos.plymouth" <<PLY
[Plymouth Theme]
Name=KaadzOS
Description=KaadzOS AMOLED boot splash
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/kaadzos
ScriptFile=/usr/share/plymouth/themes/kaadzos/kaadzos.script
PLY

# Flat black backdrop: the two SetBackground calls used to bookend a subtle
# gradient; a single colour keeps the splash AMOLED-flat.
cat > "$ply_dir/kaadzos.script" <<PSCRIPT
# KaadzOS AMOLED boot splash (generated from theme/palette by theme/generate.sh).
Window.SetBackgroundTopColor($splash_bg);
Window.SetBackgroundBottomColor($splash_bg);

win_w = Window.GetWidth();
win_h = Window.GetHeight();

logo_image = Image("logo.png");
logo_w = logo_image.GetWidth();
logo_h = logo_image.GetHeight();
max_w = win_w * 0.20;
if (logo_w > max_w) {
    ratio = max_w / logo_w;
    logo_image = logo_image.Scale(max_w, logo_h * ratio);
}

logo_sprite = Sprite(logo_image);
logo_x = (win_w - logo_image.GetWidth()) / 2;
logo_y = (win_h - logo_image.GetHeight()) / 2;
logo_sprite.SetPosition(logo_x, logo_y, 1);

# One thin accent line under the mark. The boot splash cannot read a user's
# accent choice, so it uses the palette's white default.
line_image = Image("line.png");
line_w = win_w * 0.24;
line_h = line_image.GetHeight() * (line_w / line_image.GetWidth());
if (line_h < 2) {
    line_h = 2;
}
line_image = line_image.Scale(line_w, line_h);
line_sprite = Sprite(line_image);
line_sprite.SetPosition((win_w - line_image.GetWidth()) / 2,
                        logo_y + logo_image.GetHeight() + 24,
                        1);
PSCRIPT

# The new K mark is the boot logo when it is present. The committed Calamares
# tile stays as the fallback for a tree without the mark asset.
if [ -f "$wall_dir/kaadzos-mark.png" ]; then
  cp "$wall_dir/kaadzos-mark.png" "$ply_dir/logo.png"
else
  cp "$cal_brand/logo.png" "$ply_dir/logo.png"
fi

# ---------------------------------------------------------------- PNG artwork
# The wallpaper raster and the Calamares artwork all come from the same
# palette. The PNGs are committed, so a machine without Python still builds a
# complete image; re-run this script after touching theme/palette.
py=
for candidate in python3 python; do
  if command -v "$candidate" >/dev/null 2>&1; then
    py=$candidate
    break
  fi
done

if [ -n "$py" ]; then
  "$py" "$here/render-artwork.py" "$wall_dir" "$cal_brand" \
    "$KAADZ_BG" "$KAADZ_BG_ALT" "$KAADZ_SURFACE" "$KAADZ_BORDER" \
    "$KAADZ_FG" "$KAADZ_FG_ALT" "$KAADZ_FG_MUTED" \
    "$KAADZ_ACCENT" "$KAADZ_ACCENT_ALT"
  # The image slideshow has no text layer, so bake the install copy into the
  # panel with the same Inter Tight face as the website. Pillow is only needed
  # for this local regeneration step; the resulting PNG is committed.
  "$py" "$here/render-slides.py" "$cal_brand" \
    "$here/../site/public/fonts/inter-tight-latin.woff2" \
    "$KAADZ_FG" "$KAADZ_FG_ALT" "$KAADZ_FG_MUTED" "$KAADZ_BORDER"
else
  echo "python3/python not found; kept the committed PNG artwork."
fi

echo "KaadzOS theme configs generated into config/includes.chroot."
