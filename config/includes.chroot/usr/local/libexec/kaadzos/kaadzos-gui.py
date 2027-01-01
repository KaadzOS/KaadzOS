#!/usr/bin/env python3
"""KaadzOS Settings and Control Centre: one GTK 3 application, two windows.

This replaces the zenity dialog chains. It is plain GTK 3 with PyGObject, which
the image already carries (python3-gi and gir1.2-gtk-3.0), so it adds no
package and no toolkit. The window is a real application window: a title bar
with the title and a close button, a left sidebar with the pages, and the
content on the right in grouped rows with real switches, sliders and buttons.

The look comes from theme/palette: a true-black background, Inter Tight, white
text, and the accent the user chose in ~/.config/kaadzos/theme.conf (default
white) for the selected sidebar row, the switches, the sliders and the focus
rings.

The sh helpers keep the work. Every row runs `kaadzos-settings` or
`kaadzos-control` with the same subcommand a terminal uses, so the window adds
no second implementation of a setting and the helpers stay testable without a
display. The GTK import stays inside main(), so the page table, the state
parser and the stylesheet can be tested without a display.
"""
import os
import re
import subprocess
import sys
import threading

# The five accent names from kaadzos-accent. The default is white.
ACCENTS = (
    ("white", "#ffffff"),
    ("green", "#22c55e"),
    ("yellow", "#eab308"),
    ("orange", "#f97316"),
    ("blue", "#3b82f6"),
)
ACCENT_HEX = dict(ACCENTS)
ACCENT_RE = re.compile(r"^#[0-9a-fA-F]{6}$")

# The seven shipped wallpapers. The mountain photo (04-fuji.png) is the
# default; the others stay in the grid. The label is what the grid shows.
DEFAULT_WALLPAPER = "04-fuji.png"
WALLPAPERS = (
    ("01-orbital.png", "Orbital"),
    ("02-alley.png", "Alley"),
    ("03-leaves.png", "Leaves"),
    ("04-fuji.png", "Fuji"),
    ("05-lamp.png", "Lamp"),
    ("06-train.png", "Train"),
    ("07-city.png", "City"),
)
WALLPAPER_DIR = "/usr/share/backgrounds/kaadzos/wallpapers"
MARK_PATH = "/usr/share/backgrounds/kaadzos/kaadzos-mark.png"

SETTINGS_CMD = "kaadzos-settings"
CONTROL_CMD = "kaadzos-control"
UPDATE_CMD = "kaadzos-update"

# Every command a row may run, so the test can prove the window never calls
# anything the image does not ship.
ALLOWED = {
    "kaadzos-settings",
    "kaadzos-control",
    "kaadzos-network",
    "kaadzos-accent",
    "kaadzos-bluetooth",
    "kaadzos-packages",
    "kaadzos-opencode",
    "kaadzos-update",
    "swaylock",
    "swaymsg",
    "systemctl",
    "pavucontrol",
}


def config_home():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.join(
        os.path.expanduser("~"), ".config")


def accent_name(path=None):
    """Return the user's accent name from theme.conf, or "white"."""
    if path is None:
        path = os.path.join(config_home(), "kaadzos", "theme.conf")
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                if line.startswith("accent="):
                    name = line.split("=", 1)[1].strip()
                    if name in ACCENT_HEX:
                        return name
    except OSError:
        pass
    return "white"


def accent_hex(path=None):
    """Return the user's accent as #rrggbb, or the white default."""
    return ACCENT_HEX[accent_name(path)]


def read_settings(path=None):
    """Parse ~/.config/kaadzos/settings.conf into a dict."""
    if path is None:
        path = os.path.join(config_home(), "kaadzos", "settings.conf")
    values = {}
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                key, value = line.split("=", 1)
                values[key] = value
    except OSError:
        pass
    return values


def parse_state(text):
    """Parse the `key=value` lines that `kaadzos-control state` prints."""
    state = {}
    for line in (text or "").splitlines():
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        if key:
            state[key] = value.strip()
    return state


def read_update_state(path=None):
    """Parse the state file that `kaadzos-update check` writes."""
    if path is None:
        cache = os.environ.get("XDG_CACHE_HOME") or os.path.join(
            os.path.expanduser("~"), ".cache")
        path = os.path.join(cache, "kaadzos", "update-state")
    values = {}
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if "=" not in line:
                    continue
                key, value = line.split("=", 1)
                values[key.strip()] = value.strip()
    except OSError:
        pass
    return values


def os_release(path=None):
    """Return the fields of os-release as a dict."""
    if path is None:
        path = os.environ.get("KAADZOS_OS_RELEASE", "/etc/os-release")
    values = {}
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if "=" not in line:
                    continue
                key, value = line.split("=", 1)
                values[key] = value.strip().strip('"')
    except OSError:
        pass
    return values


def pages(app):
    """The page table. Each page is (id, title, subtitle, rows)."""
    settings_pages = [
        ("appearance", "Appearance", "Colour, light and type", [
            {"kind": "wallpaper-grid", "label": "Wallpapers",
             "detail": "Click a wallpaper to apply it at once"},
            {"kind": "wallpaper", "label": "Wallpaper",
             "detail": "Choose any image file"},
            {"kind": "accent", "label": "Accent colour",
             "detail": "Borders, menus and highlights"},
            {"kind": "switch", "label": "Desktop clock",
             "detail": "Show the analog clock in the middle of the desktop",
             "key": "desktop_clock",
             "on": [SETTINGS_CMD, "desktop-clock", "on"],
             "off": [SETTINGS_CMD, "desktop-clock", "off"]},
            {"kind": "switch", "label": "Night light",
             "detail": "Warm colours after dark", "key": "night",
             "command": [CONTROL_CMD, "night-light"]},
            {"kind": "action", "label": "Dark style",
             "detail": "Use the dark interface",
             "command": [SETTINGS_CMD, "dark-style"]},
            {"kind": "action", "label": "Light style",
             "detail": "Use the default interface",
             "command": [SETTINGS_CMD, "light-style"]},
            {"kind": "entry", "label": "Interface font",
             "detail": "Font family and size", "key": "font",
             "value": "Inter Tight 11",
             "command": [SETTINGS_CMD, "font"]},
            {"kind": "entry", "label": "Icon theme",
             "detail": "Icon theme name", "key": "icons",
             "value": "Adwaita",
             "command": [SETTINGS_CMD, "icons"]},
        ]),
        ("input", "Input", "Keyboard and touchpad", [
            {"kind": "entry", "label": "Keyboard layout",
             "detail": "XKB layout, for example us, de or us,ru",
             "key": "keyboard", "value": "us",
             "command": [SETTINGS_CMD, "keyboard"]},
            {"kind": "switch", "label": "Touchpad tap",
             "detail": "Tap the pad to click", "key": "touchpad",
             "on": [SETTINGS_CMD, "touchpad", "on"],
             "off": [SETTINGS_CMD, "touchpad", "off"]},
        ]),
        ("display", "Display", "Arrange outputs", [
            {"kind": "action", "label": "Arrange displays",
             "detail": "Opens the output manager",
             "command": [SETTINGS_CMD, "display"]},
        ]),
        ("network", "Network", "Wired, wireless and VPN", [
            {"kind": "action", "label": "Wi-Fi and network",
             "detail": "Pick a network and enter its password",
             "command": [SETTINGS_CMD, "network"]},
        ]),
        ("printers", "Printers", "Printers, scanners and queue status", [
            {"kind": "action", "label": "Printers: manage",
             "detail": "Printer configuration",
             "command": [SETTINGS_CMD, "printer-manager"]},
            {"kind": "show", "label": "Printers: status",
             "detail": "CUPS queue state",
             "command": [SETTINGS_CMD, "printer-status"]},
            {"kind": "action", "label": "Scanner: scan",
             "detail": "Open Simple Scan",
             "command": [SETTINGS_CMD, "scanner"]},
        ]),
        ("hardware", "Hardware", "Disks, firmware, SMART and sensors", [
            {"kind": "action", "label": "Disks",
             "detail": "Open GNOME Disks",
             "command": [SETTINGS_CMD, "disks"]},
            {"kind": "action", "label": "Partitions",
             "detail": "Open GParted with polkit",
             "command": [SETTINGS_CMD, "partitions"]},
            {"kind": "action", "label": "Firmware",
             "detail": "Open GNOME Firmware",
             "command": [SETTINGS_CMD, "firmware"]},
            {"kind": "action", "label": "SMART",
             "detail": "Open GSmartControl",
             "command": [SETTINGS_CMD, "smart"]},
            {"kind": "show", "label": "Sensors",
             "detail": "lm-sensors output",
             "command": [SETTINGS_CMD, "sensors"]},
            {"kind": "show", "label": "System information",
             "detail": "inxi summary",
             "command": [SETTINGS_CMD, "system-info"]},
        ]),
        ("bluetooth", "Bluetooth", "Devices and adapter power", [
            {"kind": "switch", "label": "Bluetooth",
             "detail": "Turn the adapter on or off", "key": "bluetooth",
             "command": [CONTROL_CMD, "bluetooth-toggle"]},
            {"kind": "action", "label": "Devices",
             "detail": "Open the device manager",
             "command": [SETTINGS_CMD, "bluetooth"]},
        ]),
        ("sound", "Sound", "Volume and the mixer", [
            {"kind": "slider", "label": "Output volume",
             "detail": "Volume of the default output", "key": "volume",
             "min": 0, "max": 100,
             "command": [CONTROL_CMD, "volume-set"]},
            {"kind": "action", "label": "Mixer",
             "detail": "Per-application levels",
             "command": [SETTINGS_CMD, "sound"]},
        ]),
        ("power", "Power", "Battery, profile and session", [
            {"kind": "action", "label": "Power and session",
             "detail": "Battery, power profile and session actions",
             "command": [SETTINGS_CMD, "power"]},
        ]),
        ("packages", "Packages", "Software and optional packs", [
            {"kind": "action", "label": "Packages",
             "detail": "Software, packs and Synaptic",
             "command": [SETTINGS_CMD, "packages"]},
        ]),
        ("updates", "Updates", "KaadzOS and package updates", [
            {"kind": "value", "label": "KaadzOS version",
             "key": "update_installed"},
            {"kind": "value", "label": "Latest available",
             "key": "update_latest"},
            {"kind": "value", "label": "Package upgrades",
             "key": "update_count"},
            {"kind": "update", "label": "Check for updates",
             "detail": "Refresh the package lists and look for a newer KaadzOS desktop",
             "button": "Check now",
             "task": "check", "command": [UPDATE_CMD, "check"]},
            {"kind": "update", "label": "Install updates",
             "detail": "Install the desktop and package upgrades, then log out or reboot",
             "button": "Install",
             "task": "install", "command": [UPDATE_CMD, "install"]},
            {"kind": "update-status", "label": "Status",
             "key": "update_message"},
        ]),
        ("opencode", "OpenCode", "Opt-in coding agent", [
            {"kind": "action", "label": "OpenCode",
             "detail": "First run asks for consent",
             "command": [SETTINGS_CMD, "opencode"]},
        ]),
        ("defaults", "Defaults", "Default applications", [
            {"kind": "action", "label": "Default browser",
             "detail": "Use GNOME Web",
             "command": [SETTINGS_CMD, "browser"]},
            {"kind": "action", "label": "Default file manager",
             "detail": "Use Thunar",
             "command": [SETTINGS_CMD, "file-manager"]},
        ]),
        ("about", "About", "Version and session", [
            {"kind": "info", "label": "Version"},
            {"kind": "info", "label": "Kernel"},
            {"kind": "info", "label": "Session"},
        ]),
    ]

    power_session = [
        {"kind": "action", "label": "Lock", "detail": "Lock the screen",
         "command": [CONTROL_CMD, "lock"]},
        {"kind": "action", "label": "Log out", "detail": "Exit Sway",
         "command": [CONTROL_CMD, "logout"]},
        {"kind": "confirm", "label": "Restart",
         "detail": "Restart the computer",
         "command": [CONTROL_CMD, "reboot", "--force"],
         "question": "Restart the computer?"},
        {"kind": "confirm", "label": "Power off",
         "detail": "Shut down the computer",
         "command": [CONTROL_CMD, "poweroff", "--force"],
         "question": "Shut down the computer?"},
    ]

    control_pages = [
        ("network", "Network", "Connections and addresses", [
            {"kind": "value", "label": "Status", "key": "network"},
            {"kind": "action", "label": "Wi-Fi",
             "detail": "Pick a network and enter its password",
             "command": [CONTROL_CMD, "wifi"]},
            {"kind": "action", "label": "Network status",
             "detail": "Devices, addresses and connections",
             "command": [CONTROL_CMD, "network-status"]},
            {"kind": "action", "label": "Advanced",
             "detail": "Static address, VPN and enterprise networks",
             "command": [CONTROL_CMD, "network-advanced"]},
        ]),
        ("sound", "Sound", "Volume and mute", [
            {"kind": "slider", "label": "Output volume",
             "detail": "Volume of the default output", "key": "volume",
             "min": 0, "max": 100,
             "command": [CONTROL_CMD, "volume-set"]},
            {"kind": "switch", "label": "Mute output",
             "detail": "Silence every application", "key": "muted",
             "command": [CONTROL_CMD, "audio-mute"]},
            {"kind": "switch", "label": "Mute microphone",
             "detail": "Silence the default input", "key": "mic_muted",
             "command": [CONTROL_CMD, "mic-mute"]},
            {"kind": "action", "label": "Mixer",
             "detail": "Per-application levels",
             "command": [CONTROL_CMD, "sound-mixer"]},
        ]),
        ("display", "Display", "Brightness and colour", [
            {"kind": "slider", "label": "Brightness",
             "detail": "Screen backlight", "key": "brightness",
             "min": 1, "max": 100,
             "command": [CONTROL_CMD, "brightness-set"]},
            {"kind": "switch", "label": "Night light",
             "detail": "Warm colours after dark", "key": "night",
             "command": [CONTROL_CMD, "night-light"]},
        ]),
        ("bluetooth", "Bluetooth", "Devices and adapter power", [
            {"kind": "switch", "label": "Bluetooth",
             "detail": "Turn the adapter on or off", "key": "bluetooth",
             "command": [CONTROL_CMD, "bluetooth-toggle"]},
            {"kind": "action", "label": "Devices",
             "detail": "Open the device manager",
             "command": [CONTROL_CMD, "bluetooth-manager"]},
        ]),
        ("accent", "Accent colour", "Borders, the bar and menus", [
            {"kind": "accent", "label": "Accent colour",
             "detail": "The chosen colour repaints the desktop"},
        ]),
        ("power", "Power", "Battery and profile", [
            {"kind": "value", "label": "Battery", "key": "battery"},
            {"kind": "choice", "label": "Power profile",
             "detail": "How the computer uses power", "key": "profile",
             "options": (("performance", "Performance"),
                         ("balanced", "Balanced"),
                         ("power-saver", "Power saver")),
             "command": [CONTROL_CMD, "power-profile-set"]},
        ] + power_session),
        ("printers", "Printers and hardware", "Printers, disks and sensors", [
            {"kind": "action", "label": "Printers: manage",
             "detail": "Printers and scanners",
             "command": [SETTINGS_CMD, "printers"]},
            {"kind": "action", "label": "Hardware: tools",
             "detail": "Disks, firmware, SMART and sensors",
             "command": [SETTINGS_CMD, "hardware"]},
        ]),
        ("updates", "Updates", "KaadzOS and package updates", [
            {"kind": "value", "label": "KaadzOS version",
             "key": "update_installed"},
            {"kind": "value", "label": "Latest available",
             "key": "update_latest"},
            {"kind": "value", "label": "Package upgrades",
             "key": "update_count"},
            {"kind": "update", "label": "Check for updates",
             "detail": "Look for a newer KaadzOS desktop and new package upgrades",
             "button": "Check now",
             "task": "check", "command": [UPDATE_CMD, "check"]},
            {"kind": "update", "label": "Install updates",
             "detail": "Install them, then log out or reboot",
             "button": "Install",
             "task": "install", "command": [UPDATE_CMD, "install"]},
            {"kind": "update-status", "label": "Status",
             "key": "update_message"},
        ]),
        ("session", "Session", "Lock and end the session",
         power_session),
    ]

    if app == "control":
        return control_pages
    return settings_pages


def titles(app):
    return "KaadzOS Control Centre" if app == "control" else "KaadzOS Settings"


def css(accent):
    """The stylesheet, with the accent substituted in."""
    if not ACCENT_RE.match(accent or ""):
        accent = ACCENT_HEX["white"]
    swatches = "\n".join(
        "button.swatch-%s { background-color: %s; border-color: %s; }"
        % (name, value, value)
        for name, value in ACCENTS)
    return """
* {
    font-family: "Inter Tight", "DejaVu Sans", sans-serif;
    font-size: 15px;
    color: #ffffff;
}
window, window.background, .background {
    background-color: #000000;
    color: #ffffff;
}
headerbar {
    background-color: #000000;
    background-image: none;
    border-bottom: 1px solid #1c1c1c;
    box-shadow: none;
    min-height: 46px;
    padding: 0 6px;
}
headerbar .title {
    color: #ffffff;
    font-weight: 600;
    font-size: 15px;
}
headerbar button {
    background: transparent;
    background-image: none;
    border: 1px solid transparent;
    border-radius: 8px;
    color: #ffffff;
    padding: 4px 8px;
}
headerbar button:hover { border-color: %(accent)s; }
#sidebar {
    background-color: #000000;
    border-right: 1px solid #1c1c1c;
    padding: 14px 10px;
}
#sidebar row {
    border-radius: 8px;
    padding: 9px 14px;
    color: #b3b3b3;
}
#sidebar row:hover { color: #ffffff; }
#sidebar row:selected { background-color: %(accent)s; }
#sidebar row:selected label { color: #000000; font-weight: 600; }
#page-title { font-size: 24px; font-weight: 700; }
#page-subtitle { color: #8c8c8c; font-size: 13px; }
#group {
    background-color: #0a0a0a;
    border: 1px solid #1c1c1c;
    border-radius: 12px;
}
#group row {
    background-color: transparent;
    border-bottom: 1px solid #1c1c1c;
    padding: 12px 16px;
}
#group row:last-child { border-bottom: none; }
.row-label { font-weight: 600; }
.row-detail { color: #8c8c8c; font-size: 13px; }
button {
    background-image: none;
    background-color: #141414;
    border: 1px solid #262626;
    border-radius: 8px;
    color: #ffffff;
    padding: 6px 14px;
}
button:hover { border-color: %(accent)s; }
button:active { background-color: #000000; }
button.swatch {
    min-width: 26px;
    min-height: 26px;
    border-radius: 13px;
    padding: 0;
    border: 2px solid #262626;
}
%(swatches)s
button.swatch:focus, button.swatch:hover { border-color: %(accent)s; }
switch {
    background-color: #1f1f1f;
    background-image: none;
    border: 1px solid #2e2e2e;
    border-radius: 999px;
}
switch:checked { background-color: %(accent)s; border-color: %(accent)s; }
switch slider { background-color: #ffffff; border-radius: 999px; }
switch:checked slider { background-color: #000000; }
scale trough {
    background-color: #1f1f1f;
    min-height: 6px;
    border-radius: 3px;
}
scale highlight { background-color: %(accent)s; border-radius: 3px; }
scale slider { background-color: #ffffff; min-width: 14px; min-height: 14px; }
entry {
    background-color: #141414;
    background-image: none;
    border: 1px solid #262626;
    border-radius: 8px;
    color: #ffffff;
    padding: 6px 10px;
}
entry:focus { border-color: %(accent)s; }
radio { background-color: #141414; border: 1px solid #2e2e2e; }
radio:checked { background-color: %(accent)s; border-color: %(accent)s; }
textview, textview text {
    background-color: #000000;
    color: #ffffff;
    font-family: "JetBrains Mono", "DejaVu Sans Mono", monospace;
}
#about-mark { margin-bottom: 4px; }
button.wallpaper-tile {
    background-color: #050505;
    border: 1px solid #262626;
    border-radius: 8px;
    padding: 6px;
}
button.wallpaper-tile:hover { border-color: %(accent)s; }
button.wallpaper-tile.current {
    border: 2px solid %(accent)s;
    background-color: #0a0a0a;
}
.wallpaper-name { color: #b3b3b3; font-size: 12px; }
button.wallpaper-tile.current .wallpaper-name { color: %(accent)s; }
""" % {"accent": accent, "swatches": swatches}


def command_for(row):
    """Return the argv a row runs, or None for rows that only show state."""
    return row.get("command")


def switch_command(row, state):
    """Return the argv a switch row runs for state (True = on), or None.

    A switch row may name one command per state (on and off) instead of a
    single command. Those rows have no "command" key, so the state pair must
    be resolved first; otherwise the switch would do nothing.
    """
    on = row.get("on")
    off = row.get("off")
    if on or off:
        argv = on if state else off
        return list(argv) if argv else None
    command = command_for(row)
    return list(command) if command else None


def run_switch(row, state):
    """Run a switch row's action for state. Return True when one ran."""
    argv = switch_command(row, state)
    if not argv:
        return False
    run_action(argv)
    return True


def check_commands(app):
    """Return a list of unknown commands in the page table."""
    unknown = []
    for _page, _title, _subtitle, rows in pages(app):
        for row in rows:
            commands = []
            command = command_for(row)
            if command:
                commands.append(command)
            # A switch may name one command per state (on and off).
            for key in ("on", "off"):
                if row.get(key):
                    commands.append(row[key])
            for item in commands:
                if item[0] not in ALLOWED:
                    unknown.append(item[0])
    return unknown


def run_action(argv, capture=False):
    """Run one helper command. Returns the result when capturing output."""
    if capture:
        return subprocess.run(list(argv), capture_output=True, text=True,
                              timeout=30)
    try:
        subprocess.Popen(list(argv), start_new_session=True,
                         stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL)
    except OSError as exc:
        print("kaadzos gui: could not run %s: %s" % (argv[0], exc),
              file=sys.stderr)
    return None


def list_pages(app):
    """Print the page table as text, for the tests and for a terminal."""
    for page, title, subtitle, rows in pages(app):
        print("page\t%s\t%s" % (page, title))
        for row in rows:
            print("row\t%s\t%s\t%s\t%s" % (
                page, row.get("kind", "action"), row.get("label", ""),
                " ".join(command_for(row) or ("",))))
    return 0


def main(argv):
    app = argv[0] if argv else "settings"
    if app not in ("settings", "control"):
        print("usage: kaadzos-gui.py <settings|control> [--page PAGE]",
              file=sys.stderr)
        return 2

    page_id = None
    confirm = None
    mode = "gui"
    rest = argv[1:]
    index = 0
    while index < len(rest):
        arg = rest[index]
        if arg == "--page" and index + 1 < len(rest):
            page_id = rest[index + 1]
            index += 2
        elif arg.startswith("--page="):
            page_id = arg.split("=", 1)[1]
            index += 1
        elif arg == "--confirm" and index + 1 < len(rest):
            confirm = rest[index + 1]
            index += 2
        elif arg == "--list":
            mode = "list"
            index += 1
        elif arg == "--self-test":
            mode = "self-test"
            index += 1
        else:
            print("kaadzos-gui.py: unknown argument: %s" % arg,
                  file=sys.stderr)
            return 2

    unknown = check_commands(app)
    if unknown:
        print("kaadzos-gui.py: unknown commands: %s" % ", ".join(
            sorted(set(unknown))), file=sys.stderr)
        return 1

    if mode == "list":
        return list_pages(app)

    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import GLib, Gtk
    except (ImportError, ValueError) as exc:
        print("kaadzos gui: GTK 3 with python3-gi is missing: %s" % exc,
              file=sys.stderr)
        return 1

    check = Gtk.init_check(sys.argv)
    if not check[0]:
        print("kaadzos gui: no display, nothing to draw.", file=sys.stderr)
        return 0

    # The Wayland app_id, so the Sway float rule can find the window.
    GLib.set_prgname("kaadzos-" + app)

    if confirm is not None:
        return confirm_dialog(confirm)

    window = AppWindow(app, page_id)
    if mode == "self-test":
        return window.self_test(Gtk)
    window.connect("destroy", Gtk.main_quit)
    window.show_all()
    Gtk.main()
    return 0


def confirm_dialog(question):
    """A GTK yes/no dialog for the CLI restart and power-off actions."""
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk

    dialog = Gtk.MessageDialog(
        message_type=Gtk.MessageType.QUESTION,
        buttons=Gtk.ButtonsType.OK_CANCEL,
        text=question)
    dialog.set_title("KaadzOS")
    dialog.set_default_response(Gtk.ResponseType.CANCEL)
    response = dialog.run()
    dialog.destroy()
    return 0 if response == Gtk.ResponseType.OK else 1


class AppWindow:
    """The window itself. Defined lazily so the module imports without GTK."""

    def __new__(cls, app, page_id=None):
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import Gtk

        class Window(Gtk.Window):
            def __init__(self):
                Gtk.Window.__init__(self)
                self.app_variant = app
                self.set_title(titles(app))
                self.set_name("kaadzos-window")
                self.set_default_size(940, 660)
                self.set_border_width(0)

                accent = accent_hex()
                provider = Gtk.CssProvider()
                provider.load_from_data(css(accent).encode("utf-8"))
                screen = self.get_screen()
                if screen is not None:
                    Gtk.StyleContext.add_provider_for_screen(
                        screen, provider,
                        Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
                self.accent = accent

                header = Gtk.HeaderBar()
                header.set_show_close_button(True)
                title_label = Gtk.Label(label=titles(app))
                title_label.get_style_context().add_class("title")
                header.set_custom_title(title_label)
                self.set_titlebar(header)

                # State and the page widgets exist before the first selection
                # fires, because selecting a row builds that page at once.
                self.state = {}
                self._slider_timeout = 0
                self._extra_windows = []
                self._update_running = False
                self.update_status = None
                self.status_label = None

                body = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=0)
                self.add(body)

                self.sidebar = Gtk.ListBox()
                self.sidebar.set_name("sidebar")
                self.sidebar.set_selection_mode(Gtk.SelectionMode.SINGLE)
                self.sidebar.set_size_request(210, -1)
                self.table = pages(app)
                for index, (pid, title, _subtitle, _rows) in enumerate(self.table):
                    label = Gtk.Label(label=title, xalign=0)
                    row = Gtk.ListBoxRow()
                    row.set_name(pid)
                    row.add(label)
                    self.sidebar.add(row)
                    if (page_id and pid == page_id) or (
                            not page_id and index == 0):
                        wanted = row
                sidebar_scroll = Gtk.ScrolledWindow()
                sidebar_scroll.set_policy(Gtk.PolicyType.NEVER,
                                          Gtk.PolicyType.AUTOMATIC)
                sidebar_scroll.add(self.sidebar)
                body.pack_start(sidebar_scroll, False, False, 0)
                body.pack_start(Gtk.Separator(
                    orientation=Gtk.Orientation.VERTICAL), False, False, 0)

                self.content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                                       spacing=0)
                scroll = Gtk.ScrolledWindow()
                scroll.set_policy(Gtk.PolicyType.NEVER,
                                  Gtk.PolicyType.AUTOMATIC)
                scroll.add(self.content)
                body.pack_start(scroll, True, True, 0)

                self.stack_box = Gtk.Box(
                    orientation=Gtk.Orientation.VERTICAL, spacing=14)
                self.stack_box.set_border_width(24)
                self.content.pack_start(self.stack_box, True, True, 0)

                self.sidebar.connect("row-selected", self.on_page_selected)
                self.sidebar.select_row(wanted)

            # ------------------------------------------------------------ state
            def fetch_state(self):
                state = read_settings()
                try:
                    result = subprocess.run(
                        [CONTROL_CMD, "state"], capture_output=True,
                        text=True, timeout=15)
                    state.update(parse_state(result.stdout))
                except (OSError, subprocess.SubprocessError):
                    pass
                touchpad = state.get("touchpad") or read_settings().get(
                    "touchpad_tap", "on")
                state["touchpad"] = "on" if touchpad in ("on", "enabled") else "off"
                # The desktop clock is on unless settings.conf says off.
                clock = str(state.get("desktop_clock", "on")).lower()
                state["desktop_clock"] = "off" if clock == "off" else "on"
                # The update helper writes its result to a small state file,
                # so this page never waits for apt.
                update = read_update_state()
                fallback = os_release().get("VERSION_ID") or "Unknown"
                state["update_installed"] = (
                    update.get("installed_version") or fallback)
                state["update_latest"] = (
                    update.get("latest_version") or "Not checked")
                state["update_count"] = (
                    update.get("upgrade_count") or "0")
                state["update_message"] = (
                    update.get("message") or "Not checked yet.")
                return state

            def refresh_state(self):
                self.state = self.fetch_state()

            # ------------------------------------------------------------ rows
            def on_page_selected(self, _listbox, row):
                if row is None:
                    return
                for child in self.stack_box.get_children():
                    self.stack_box.remove(child)
                page = None
                for entry in self.table:
                    if entry[0] == row.get_name():
                        page = entry
                        break
                if page is None:
                    return
                self.refresh_state()
                self.status_label = None
                pid, title, subtitle, rows = page
                heading = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                                  spacing=12)
                box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
                title_label = Gtk.Label(label=title, xalign=0)
                title_label.set_name("page-title")
                subtitle_label = Gtk.Label(label=subtitle, xalign=0)
                subtitle_label.set_name("page-subtitle")
                box.pack_start(title_label, False, False, 0)
                box.pack_start(subtitle_label, False, False, 0)
                heading.pack_start(box, True, True, 0)
                self.stack_box.pack_start(heading, False, False, 0)

                if pid == "about":
                    mark = self.about_mark()
                    if mark is not None:
                        self.stack_box.pack_start(mark, False, False, 0)

                group = Gtk.ListBox()
                group.set_name("group")
                group.set_selection_mode(Gtk.SelectionMode.NONE)
                for row_data in rows:
                    group.add(self.build_row(pid, row_data))
                self.stack_box.pack_start(group, False, False, 0)
                self.stack_box.pack_start(
                    Gtk.Label(label=""), False, False, 0)
                self.stack_box.show_all()

            def build_row(self, page, row):
                from gi.repository import Gtk

                outer = Gtk.ListBoxRow()
                outer.set_activatable(False)
                line = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                               spacing=16)
                text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
                label = Gtk.Label(label=row.get("label", ""), xalign=0)
                label.get_style_context().add_class("row-label")
                text.pack_start(label, False, False, 0)
                detail = row.get("detail")
                if detail:
                    sub = Gtk.Label(label=detail, xalign=0)
                    sub.get_style_context().add_class("row-detail")
                    sub.set_line_wrap(True)
                    text.pack_start(sub, False, False, 0)
                line.pack_start(text, True, True, 0)

                kind = row.get("kind", "action")
                if kind == "action":
                    line.pack_start(self.plain_action(row), False, False, 0)
                elif kind == "show":
                    line.pack_start(self.plain_action(row, "Show"), False,
                                    False, 0)
                elif kind == "confirm":
                    line.pack_start(self.confirm_action(row), False, False, 0)
                elif kind == "switch":
                    line.pack_start(self.switch_widget(row), False, False, 0)
                elif kind == "slider":
                    line.pack_start(self.slider_widget(row), True, True, 0)
                elif kind == "entry":
                    line.pack_start(self.entry_widget(row), False, False, 0)
                elif kind == "choice":
                    line.pack_start(self.choice_widget(row), False, False, 0)
                elif kind == "accent":
                    line.pack_start(self.accent_widget(), False, False, 0)
                elif kind == "wallpaper-grid":
                    outer.add(self.wallpaper_grid_widget(row))
                    return outer
                elif kind == "wallpaper":
                    line.pack_start(self.wallpaper_widget(), False, False, 0)
                elif kind == "update":
                    line.pack_start(self.update_widget(row), False, False, 0)
                elif kind == "update-status":
                    text = self.update_status or self.state.get(
                        row.get("key", ""), "Not checked yet.")
                    widget = Gtk.Label(label=text, xalign=1)
                    widget.get_style_context().add_class("row-detail")
                    self.status_label = widget
                    line.pack_start(widget, False, False, 0)
                elif kind == "info":
                    line.pack_start(self.info_widget(row), False, False, 0)
                elif kind == "value":
                    value = self.state.get(row.get("key", ""), "Unavailable")
                    label = Gtk.Label(label=value, xalign=1)
                    label.get_style_context().add_class("row-detail")
                    line.pack_start(label, False, False, 0)
                outer.add(line)
                return outer

            def plain_action(self, row, label="Open"):
                from gi.repository import Gtk
                button = Gtk.Button(label=label)
                button.connect("clicked", self.on_action, row)
                return button

            def on_action(self, _button, row):
                command = command_for(row)
                if not command:
                    return
                if row.get("kind") == "show":
                    result = run_action(command, capture=True)
                    text = ((result.stdout or "") + (result.stderr or "")).strip()
                    self.show_text(row.get("label", "Output"),
                                   text or "No output.")
                    return
                run_action(command)
                self.after_action()

            def confirm_action(self, row):
                from gi.repository import Gtk
                button = Gtk.Button(label="Run")
                button.connect("clicked", self.on_confirm, row)
                return button

            def on_confirm(self, _button, row):
                from gi.repository import Gtk
                dialog = Gtk.MessageDialog(
                    transient_for=self,
                    message_type=Gtk.MessageType.QUESTION,
                    buttons=Gtk.ButtonsType.OK_CANCEL,
                    text=row.get("question", "Continue?"))
                dialog.set_default_response(Gtk.ResponseType.CANCEL)
                response = dialog.run()
                dialog.destroy()
                if response == Gtk.ResponseType.OK:
                    run_action(command_for(row))
                    self.after_action()

            def switch_widget(self, row):
                from gi.repository import Gtk
                switch = Gtk.Switch()
                key = row.get("key", "")
                value = self.state.get(key, "off")
                switch.set_active(str(value).lower() in ("on", "yes", "true", "muted"))
                switch.connect("state-set", self.on_switch, row)
                return switch

            def on_switch(self, _switch, state, row):
                if not run_switch(row, state):
                    return False
                self.after_action()
                return False

            def slider_widget(self, row):
                from gi.repository import Gtk
                scale = Gtk.Scale.new_with_range(
                    Gtk.Orientation.HORIZONTAL,
                    float(row.get("min", 0)), float(row.get("max", 100)), 1)
                scale.set_draw_value(True)
                scale.set_value_pos(Gtk.PositionType.RIGHT)
                scale.set_size_request(240, -1)
                try:
                    value = float(self.state.get(row.get("key", ""), 0) or 0)
                except ValueError:
                    value = 0.0
                scale.set_value(value)
                scale.connect("value-changed", self.on_slider, row)
                return scale

            def on_slider(self, scale, row):
                from gi.repository import GLib
                command = command_for(row)
                if not command:
                    return
                value = int(round(scale.get_value()))
                if self._slider_timeout:
                    GLib.source_remove(self._slider_timeout)
                self._slider_timeout = GLib.timeout_add(
                    250, self.on_slider_apply, list(command) + [str(value)])

            def on_slider_apply(self, argv):
                from gi.repository import GLib
                self._slider_timeout = 0
                run_action(argv)
                return GLib.SOURCE_REMOVE

            def entry_widget(self, row):
                from gi.repository import Gtk
                box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                              spacing=8)
                entry = Gtk.Entry()
                entry.set_width_chars(22)
                key = row.get("key", "")
                value = self.state.get(key) or read_settings().get(
                    "keyboard_layout" if key == "keyboard" else key,
                    row.get("value", ""))
                entry.set_text(value)
                button = Gtk.Button(label="Set")
                button.connect("clicked",
                               lambda _widget: self.on_entry(row, entry))
                entry.connect("activate", lambda _widget: self.on_entry(row, entry))
                box.pack_start(entry, False, False, 0)
                box.pack_start(button, False, False, 0)
                return box

            def on_entry(self, row, entry):
                value = entry.get_text().strip()
                if not value:
                    return
                run_action(list(command_for(row)) + [value])
                self.after_action()

            def choice_widget(self, row):
                from gi.repository import Gtk
                box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                              spacing=10)
                current = self.state.get(row.get("key", ""), "")
                first = None
                for value, label in row.get("options", ()):
                    button = Gtk.RadioButton.new_with_label_from_widget(
                        first, label)
                    if first is None:
                        first = button
                    button.set_active(value == current)
                    button.connect("toggled", self.on_choice, row, value)
                    box.pack_start(button, False, False, 0)
                return box

            def on_choice(self, button, row, value):
                if not button.get_active():
                    return
                if value == self.state.get(row.get("key", "")):
                    return
                run_action(list(command_for(row)) + [value])
                self.after_action()

            def accent_widget(self):
                from gi.repository import Gtk
                box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                              spacing=10)
                current = accent_name()
                for name, value in ACCENTS:
                    button = Gtk.Button()
                    button.set_name("kaadzos-swatch-" + name)
                    button.get_style_context().add_class("swatch")
                    button.get_style_context().add_class("swatch-" + name)
                    button.set_tooltip_text(name)
                    if name == current:
                        button.set_relief(Gtk.ReliefStyle.NORMAL)
                    button.connect("clicked", self.on_accent, name)
                    box.pack_start(button, False, False, 0)
                return box

            def on_accent(self, _button, name):
                run_action(["kaadzos-accent", name])
                self.after_action()
                # Repaint with the new colour once the helper has written it.
                from gi.repository import GLib
                GLib.timeout_add(600, self.repaint)

            def repaint(self):
                from gi.repository import Gtk
                accent = accent_hex()
                provider = Gtk.CssProvider()
                provider.load_from_data(css(accent).encode("utf-8"))
                screen = self.get_screen()
                if screen is not None:
                    Gtk.StyleContext.add_provider_for_screen(
                        screen, provider,
                        Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1)
                self.sidebar.unselect_all()
                self.sidebar.select_row(self.sidebar.get_row_at_index(0))
                return False

            def wallpaper_widget(self):
                from gi.repository import Gtk
                button = Gtk.Button(label="Choose file")
                button.connect("clicked", self.on_wallpaper)
                return button

            def about_mark(self):
                """The K mark at the top of About; skip it when it is missing."""
                from gi.repository import Gtk, GdkPixbuf
                if not os.path.isfile(MARK_PATH):
                    return None
                try:
                    pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(
                        MARK_PATH, 54, 54, True)
                except Exception:
                    return None
                image = Gtk.Image.new_from_pixbuf(pixbuf)
                image.set_name("about-mark")
                image.set_halign(Gtk.Align.START)
                return image

            def current_wallpaper_path(self):
                value = self.state.get("wallpaper") or read_settings().get(
                    "wallpaper")
                if value and os.path.isfile(value):
                    return value
                return os.path.join(WALLPAPER_DIR, DEFAULT_WALLPAPER)

            def wallpaper_grid_widget(self, row):
                """A four-column thumbnail grid; one click applies the choice."""
                from gi.repository import Gtk
                box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
                label = Gtk.Label(label=row.get("label", "Wallpapers"), xalign=0)
                label.get_style_context().add_class("row-label")
                detail = Gtk.Label(label=row.get("detail", ""), xalign=0)
                detail.get_style_context().add_class("row-detail")
                box.pack_start(label, False, False, 0)
                box.pack_start(detail, False, False, 0)

                flow = Gtk.FlowBox()
                flow.set_max_children_per_line(4)
                flow.set_min_children_per_line(4)
                flow.set_homogeneous(True)
                flow.set_selection_mode(Gtk.SelectionMode.NONE)
                flow.set_row_spacing(10)
                flow.set_column_spacing(10)
                current = self.current_wallpaper_path()
                for filename, title in WALLPAPERS:
                    path = os.path.join(WALLPAPER_DIR, filename)
                    button = Gtk.Button()
                    tile = Gtk.Box(orientation=Gtk.Orientation.VERTICAL,
                                   spacing=5)
                    preview = self.wallpaper_thumbnail(path, title)
                    name = Gtk.Label(label=title, xalign=0.5)
                    name.get_style_context().add_class("wallpaper-name")
                    tile.pack_start(preview, True, True, 0)
                    tile.pack_start(name, False, False, 0)
                    button.add(tile)
                    button.get_style_context().add_class("wallpaper-tile")
                    if os.path.realpath(path) == os.path.realpath(current):
                        button.get_style_context().add_class("current")
                    button.set_tooltip_text(path)
                    button.connect("clicked", self.on_wallpaper_choice, path)
                    flow.add(button)
                box.pack_start(flow, False, False, 0)
                return box

            def wallpaper_thumbnail(self, path, title):
                from gi.repository import Gtk, GdkPixbuf
                if os.path.isfile(path):
                    try:
                        pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(
                            path, 196, 110, False)
                        image = Gtk.Image.new_from_pixbuf(pixbuf)
                        image.set_size_request(196, 110)
                        return image
                    except Exception:
                        pass
                image = Gtk.Image.new_from_icon_name(
                    "preferences-desktop-wallpaper", Gtk.IconSize.DIALOG)
                image.set_size_request(196, 110)
                image.set_tooltip_text("%s (file missing)" % title)
                return image

            def on_wallpaper_choice(self, button, path):
                run_action([SETTINGS_CMD, "wallpaper", path])
                # The page reload after the helper returns redraws the grid and
                # moves the accent border to the new choice. Mark this tile now
                # so the click has immediate feedback.
                button.get_style_context().add_class("current")
                self.after_action()

            def on_wallpaper(self, _button):
                from gi.repository import Gtk
                chooser = Gtk.FileChooserDialog(
                    title="Choose a wallpaper", transient_for=self,
                    action=Gtk.FileChooserAction.OPEN)
                chooser.add_buttons("Cancel", Gtk.ResponseType.CANCEL,
                                    "Use", Gtk.ResponseType.OK)
                images = Gtk.FileFilter()
                images.set_name("Images")
                for pattern in ("*.png", "*.jpg", "*.jpeg", "*.webp", "*.svg"):
                    images.add_pattern(pattern)
                chooser.add_filter(images)
                response = chooser.run()
                path = chooser.get_filename()
                chooser.destroy()
                if response == Gtk.ResponseType.OK and path:
                    run_action([SETTINGS_CMD, "wallpaper", path])
                    self.after_action()

            def info_widget(self, row):
                from gi.repository import Gtk
                release = os_release()
                label = row.get("label", "")
                if label == "Version":
                    value = release.get("PRETTY_NAME") or "KaadzOS"
                elif label == "Kernel":
                    value = os.uname().release
                else:
                    value = os.environ.get("XDG_CURRENT_DESKTOP") or "Sway"
                widget = Gtk.Label(label=value, xalign=1)
                widget.get_style_context().add_class("row-detail")
                return widget

            def update_widget(self, row):
                from gi.repository import Gtk
                label = row.get("button") or "Check now"
                button = Gtk.Button(label=label)
                button.connect("clicked", self.on_update, row)
                return button

            def on_update(self, button, row):
                """Run the update helper off the main loop, then reload."""
                from gi.repository import GLib
                if self._update_running:
                    return
                task = row.get("task") or "check"
                command = command_for(row) or [UPDATE_CMD, task]
                self._update_running = True
                self.update_status = "Checking..." if task == "check" \
                    else "Installing..."
                if self.status_label is not None:
                    self.status_label.set_text(self.update_status)
                button.set_sensitive(False)

                def work():
                    try:
                        subprocess.run(list(command), capture_output=True,
                                       text=True, timeout=3600)
                    except (OSError, subprocess.SubprocessError):
                        pass
                    GLib.idle_add(self.update_finished)

                threading.Thread(target=work, daemon=True).start()

            def update_finished(self):
                self._update_running = False
                self.update_status = None
                self.reload()
                return False

            # ----------------------------------------------------------- extras
            def after_action(self):
                from gi.repository import GLib
                GLib.timeout_add(500, self.reload)

            def reload(self):
                row = self.sidebar.get_selected_row()
                if row is not None:
                    self.on_page_selected(self.sidebar, row)
                return False

            def show_text(self, title, text):
                from gi.repository import Gtk
                window = Gtk.Window()
                window.set_title(title)
                window.set_default_size(720, 460)
                window.set_transient_for(self)
                header = Gtk.HeaderBar()
                header.set_show_close_button(True)
                header.set_title(title)
                window.set_titlebar(header)
                view = Gtk.TextView()
                view.set_editable(False)
                view.set_cursor_visible(False)
                view.get_buffer().set_text(text)
                scroll = Gtk.ScrolledWindow()
                scroll.add(view)
                window.add(scroll)
                window.show_all()
                # Keep a reference, or the window is collected at once.
                self._extra_windows.append(window)
                window.connect("destroy",
                               lambda _w: self._extra_windows.remove(window)
                               if window in self._extra_windows else None)

            def self_test(self, Gtk):
                """Build every page, then report what was drawn."""
                built = 0
                for index, (pid, title, _subtitle, rows) in enumerate(self.table):
                    self.sidebar.select_row(self.sidebar.get_row_at_index(index))
                    while Gtk.events_pending():
                        Gtk.main_iteration_do(False)
                    if not rows:
                        return 1
                    built += 1
                print("kaadzos-gui: %s built %d pages" % (
                    self.app_variant, built))
                return 0

        return Window()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
