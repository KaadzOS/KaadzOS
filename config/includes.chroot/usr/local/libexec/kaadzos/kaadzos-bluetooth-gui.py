#!/usr/bin/env python3
"""KaadzOS Bluetooth: a plain GTK 3 page over bluetoothctl.

This replaces blueman-manager as the window the desktop opens. It is the same
house style as kaadzos-gui.py: true black, Inter Tight, white text and the
accent from ~/.config/kaadzos/theme.conf, with plain GTK 3 and no new package.
Blueman stays installed and an Advanced button opens blueman-manager for the
fiddly cases (pairing codes, audio profiles).

Every bluetoothctl call is bounded with a timeout, because bluetoothctl waits
for bluetoothd when the service is skipped (a machine with no adapter). A
missing adapter, a missing bluetoothctl or an inactive daemon gives a clear
"No Bluetooth adapter" state instead of a hang. The parsing and action helpers
are plain Python so the tests can check them with a fake bluetoothctl and no
display.
"""
import os
import re
import subprocess
import sys
import threading

ACCENTS = {
    "white": "#ffffff",
    "green": "#22c55e",
    "yellow": "#eab308",
    "orange": "#f97316",
    "blue": "#3b82f6",
}
ACCENT_RE = re.compile(r"^#[0-9a-fA-F]{6}$")
BTCTL = "bluetoothctl"
BT_TIMEOUT = 10


def config_home():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.join(
        os.path.expanduser("~"), ".config")


def accent_hex(path=None):
    if path is None:
        path = os.path.join(config_home(), "kaadzos", "theme.conf")
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                if line.startswith("accent="):
                    name = line.split("=", 1)[1].strip()
                    if name in ACCENTS:
                        return ACCENTS[name]
    except OSError:
        pass
    return ACCENTS["white"]


def css(accent):
    if not ACCENT_RE.match(accent or ""):
        accent = ACCENTS["white"]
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
headerbar .title { color: #ffffff; font-weight: 600; font-size: 15px; }
headerbar button {
    background: transparent;
    background-image: none;
    border: 1px solid transparent;
    border-radius: 8px;
    color: #ffffff;
    padding: 4px 8px;
}
headerbar button:hover { border-color: %(accent)s; }
#page-title { font-size: 24px; font-weight: 700; }
#page-subtitle { color: #8c8c8c; font-size: 13px; }
#status { color: #b3b3b3; font-size: 13px; }
#status.error { color: #ff5c5c; }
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
.dev-name { font-weight: 600; }
.dev-detail { color: #8c8c8c; font-size: 13px; }
.dev-state { color: #b3b3b3; font-size: 13px; }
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
button.small { padding: 3px 10px; font-size: 13px; }
switch {
    background-color: #1f1f1f;
    background-image: none;
    border: 1px solid #2e2e2e;
    border-radius: 999px;
}
switch:checked { background-color: %(accent)s; border-color: %(accent)s; }
switch slider { background-color: #ffffff; border-radius: 999px; }
switch:checked slider { background-color: #000000; }
scrollbar slider {
    background-color: rgba(255, 255, 255, 0.22);
    border: none;
    min-width: 4px;
    min-height: 4px;
}
""" % {"accent": accent}


def btl(args, timeout=BT_TIMEOUT):
    """Run one bluetoothctl call, always bounded. Returns (rc, out, err)."""
    try:
        result = subprocess.run(
            [BTCTL] + list(args), capture_output=True, text=True,
            timeout=timeout)
    except FileNotFoundError:
        return 127, "", "BlueZ (bluetoothctl) is not installed."
    except subprocess.TimeoutExpired:
        return 124, "", "Bluetooth did not answer."
    except OSError as exc:
        return 1, "", str(exc)
    return result.returncode, result.stdout, result.stderr


def has_btctl():
    for directory in os.environ.get("PATH", "").split(os.pathsep):
        if directory and os.access(os.path.join(directory, BTCTL), os.X_OK):
            return True
    return False


def find_program(name):
    for directory in os.environ.get("PATH", "").split(os.pathsep):
        if not directory:
            continue
        candidate = os.path.join(directory, name)
        if os.access(candidate, os.X_OK):
            return candidate
    return None


def controller():
    """Return (mac, name) of the first controller, or ("", "")."""
    rc, out, _err = btl(["list"])
    if rc != 0:
        return "", ""
    for line in out.splitlines():
        parts = line.strip().split(None, 2)
        if len(parts) >= 2 and parts[0] == "Controller":
            return parts[1], parts[2] if len(parts) > 2 else ""
    return "", ""


def controller_powered():
    rc, out, _err = btl(["show"])
    if rc != 0:
        return False
    for line in out.splitlines():
        if line.strip().startswith("Powered:"):
            return line.split(":", 1)[1].strip() == "yes"
    return False


def parse_devices(text):
    """Parse `bluetoothctl devices`: 'Device MAC Name'."""
    devices = []
    for line in text.splitlines():
        parts = line.strip().split(None, 2)
        if len(parts) >= 2 and parts[0] == "Device":
            devices.append({
                "mac": parts[1],
                "name": parts[2] if len(parts) > 2 else parts[1],
            })
    return devices


def device_info(mac):
    rc, out, _err = btl(["info", mac])
    info = {"paired": False, "connected": False, "trusted": False}
    if rc != 0:
        return info
    for line in out.splitlines():
        key, _sep, value = line.strip().partition(":")
        key = key.strip().lower()
        value = value.strip().lower()
        if key == "paired":
            info["paired"] = value == "yes"
        elif key == "connected":
            info["connected"] = value == "yes"
        elif key == "trusted":
            info["trusted"] = value == "yes"
    return info


def list_devices():
    """Known and nearby devices with their paired/connected state."""
    rc, out, _err = btl(["devices"])
    if rc != 0:
        return []
    devices = []
    for entry in parse_devices(out)[:32]:
        state = device_info(entry["mac"])
        entry.update(state)
        devices.append(entry)
    devices.sort(key=lambda dev: (0 if dev["connected"] else 1,
                                  0 if dev["paired"] else 1,
                                  dev["name"].lower()))
    return devices


def probe():
    info = {
        "btctl": has_btctl(),
        "mac": "",
        "name": "",
        "powered": False,
        "devices": [],
        "error": "",
    }
    if not info["btctl"]:
        info["error"] = "BlueZ (bluetoothctl) is not installed."
        return info
    info["mac"], info["name"] = controller()
    if not info["mac"]:
        info["error"] = "No Bluetooth adapter"
        return info
    info["powered"] = controller_powered()
    if info["powered"]:
        info["devices"] = list_devices()
    else:
        info["devices"] = list_devices()
    return info


def action(kind, mac=""):
    """Run one device or adapter action. Returns (ok, message)."""
    if kind == "power-on":
        rc, out, err = btl(["power", "on"])
        return (rc == 0), (err or out or "Could not turn Bluetooth on.").strip()
    if kind == "power-off":
        rc, out, err = btl(["power", "off"])
        return (rc == 0), (err or out or "Could not turn Bluetooth off.").strip()
    if kind == "scan":
        rc, out, err = btl(["--timeout", "8", "scan", "on"], timeout=12)
        # A scan ends with "Device ..." lines; timing out is a normal end.
        return True, "Scan finished."
    if kind not in ("pair", "connect", "disconnect", "remove") or not mac:
        return False, "Unknown Bluetooth action."
    if not re.match(r"^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$", mac):
        return False, "That device address is not valid."
    command = {
        "pair": ["pair", mac],
        "connect": ["connect", mac],
        "disconnect": ["disconnect", mac],
        "remove": ["remove", mac],
    }[kind]
    rc, out, err = btl(command, timeout=25)
    text = (out or err or "").strip().splitlines()
    message = " ".join(line.strip() for line in text[-3:]).strip()
    if rc == 0 and "Failed" not in (out + err):
        labels = {
            "pair": "Paired with %s." % mac,
            "connect": "Connected to %s." % mac,
            "disconnect": "Disconnected from %s." % mac,
            "remove": "Removed %s." % mac,
        }
        return True, labels[kind]
    if not message:
        message = "bluetoothctl could not %s %s." % (kind, mac)
    return False, message


def print_list():
    info = probe()
    print("btctl=%s" % ("yes" if info["btctl"] else "no"))
    print("adapter=%s" % (info["mac"] or "none"))
    print("name=%s" % info["name"])
    print("powered=%s" % ("yes" if info["powered"] else "no"))
    if info["error"]:
        print("error=%s" % info["error"])
    for dev in info["devices"]:
        state = "connected" if dev["connected"] else (
            "paired" if dev["paired"] else "nearby")
        print("dev=%s\t%s\t%s" % (state, dev["mac"], dev["name"]))
    return 0


def main(argv):
    if "--list" in argv:
        return print_list()
    if "--action" in argv:
        index = argv.index("--action")
        kind = argv[index + 1] if index + 1 < len(argv) else ""
        mac = argv[index + 2] if index + 2 < len(argv) else ""
        ok, message = action(kind, mac)
        print(message)
        return 0 if ok else 1

    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import GLib, Gtk
    except (ImportError, ValueError) as exc:
        print("kaadzos-bluetooth: GTK 3 with python3-gi is missing: %s" % exc,
              file=sys.stderr)
        return 1

    check = Gtk.init_check(sys.argv)
    if not check[0]:
        print("kaadzos-bluetooth: no display, nothing to draw.",
              file=sys.stderr)
        return 0

    GLib.set_prgname("kaadzos-bluetooth")

    class BluetoothWindow(Gtk.Window):
        def __init__(self):
            Gtk.Window.__init__(self)
            self.set_title("Bluetooth")
            self.set_default_size(720, 660)
            self.set_border_width(0)
            self._busy = False
            self.info = probe()
            accent = accent_hex()
            provider = Gtk.CssProvider()
            provider.load_from_data(css(accent).encode("utf-8"))
            screen = self.get_screen()
            if screen is not None:
                Gtk.StyleContext.add_provider_for_screen(
                    screen, provider,
                    Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

            header = Gtk.HeaderBar()
            header.set_show_close_button(True)
            title_label = Gtk.Label(label="Bluetooth")
            title_label.get_style_context().add_class("title")
            header.set_custom_title(title_label)
            self.set_titlebar(header)

            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
            box.set_border_width(24)
            self.add(box)

            heading = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            title = Gtk.Label(label="Bluetooth", xalign=0)
            title.set_name("page-title")
            self.subtitle = Gtk.Label(label="", xalign=0)
            self.subtitle.set_name("page-subtitle")
            heading.pack_start(title, False, False, 0)
            heading.pack_start(self.subtitle, False, False, 0)
            box.pack_start(heading, False, False, 0)

            controls = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL,
                               spacing=12)
            self.power_switch = Gtk.Switch()
            self.power_switch.set_valign(Gtk.Align.CENTER)
            self.power_switch.connect("state-set", self.on_power)
            self.scan_button = Gtk.Button(label="Scan")
            self.scan_button.connect("clicked", self.on_scan)
            advanced = Gtk.Button(label="Advanced")
            advanced.set_tooltip_text(
                "Open Blueman for pairing codes and audio profiles")
            advanced.connect("clicked", self.on_advanced)
            controls.pack_start(self.power_switch, False, False, 0)
            controls.pack_start(self.scan_button, False, False, 0)
            controls.pack_end(advanced, False, False, 0)
            box.pack_start(controls, False, False, 0)

            self.status = Gtk.Label(label="", xalign=0)
            self.status.set_name("status")
            self.status.set_line_wrap(True)
            box.pack_start(self.status, False, False, 0)

            scroll = Gtk.ScrolledWindow()
            scroll.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
            self.group = Gtk.ListBox()
            self.group.set_name("group")
            self.group.set_selection_mode(Gtk.SelectionMode.NONE)
            scroll.add(self.group)
            box.pack_start(scroll, True, True, 0)

            self.refresh()

        def set_status(self, text, error=False):
            ctx = self.status.get_style_context()
            if error:
                ctx.add_class("error")
            else:
                ctx.remove_class("error")
            self.status.set_text(text)

        def show_info(self, info, message="", is_error=False):
            for child in self.group.get_children():
                self.group.remove(child)
            self.info = info
            has_adapter = bool(info["mac"])
            self.power_switch.set_sensitive(has_adapter)
            self.power_switch.handler_block_by_func(self.on_power)
            self.power_switch.set_active(bool(info["powered"]))
            self.power_switch.handler_unblock_by_func(self.on_power)
            self.scan_button.set_sensitive(has_adapter and info["powered"])
            if not has_adapter:
                self.subtitle.set_text("No Bluetooth adapter")
            elif info["powered"]:
                self.subtitle.set_text("%s is on" % (info["name"] or info["mac"]))
            else:
                self.subtitle.set_text("%s is off" % (info["name"] or info["mac"]))
            if message:
                self.set_status(message, error=is_error)
            elif info["error"]:
                self.set_status(info["error"], error=True)
            elif not has_adapter:
                self.set_status("No Bluetooth adapter", error=True)
            elif not info["devices"]:
                self.set_status("No devices found. Press Scan.", error=False)
            else:
                self.set_status("Select a device action.", error=False)
            if not info["devices"] and has_adapter:
                row = Gtk.ListBoxRow()
                row.set_activatable(False)
                empty = Gtk.Label(label="No devices found.", xalign=0)
                empty.get_style_context().add_class("dev-detail")
                row.add(empty)
                self.group.add(row)
            for dev in info["devices"]:
                self.group.add(self.device_row(dev))
            self.group.show_all()

        def device_row(self, dev):
            row = Gtk.ListBoxRow()
            row.set_activatable(False)
            line = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
            text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            name = Gtk.Label(label=dev["name"], xalign=0)
            name.get_style_context().add_class("dev-name")
            detail = Gtk.Label(label=dev["mac"], xalign=0)
            detail.get_style_context().add_class("dev-detail")
            text.pack_start(name, False, False, 0)
            text.pack_start(detail, False, False, 0)
            line.pack_start(text, True, True, 0)
            if dev["connected"]:
                state_text = "Connected"
            elif dev["paired"]:
                state_text = "Paired"
            else:
                state_text = "Nearby"
            state = Gtk.Label(label=state_text, xalign=1)
            state.get_style_context().add_class("dev-state")
            line.pack_start(state, False, False, 0)

            if not dev["paired"]:
                self.add_button(line, "Pair", "pair", dev)
            if dev["connected"]:
                self.add_button(line, "Disconnect", "disconnect", dev)
            elif dev["paired"]:
                self.add_button(line, "Connect", "connect", dev)
            if dev["paired"]:
                self.add_button(line, "Remove", "remove", dev)
            row.add(line)
            return row

        def add_button(self, line, label, kind, dev):
            button = Gtk.Button(label=label)
            button.get_style_context().add_class("small")
            button.connect("clicked", self.on_device_action, kind, dev)
            line.pack_start(button, False, False, 0)

        def refresh(self, message="", is_error=False):
            self.show_info(probe(), message, is_error)

        def run_off_thread(self, work, done):
            if self._busy:
                return
            self._busy = True

            def runner():
                result = work()
                GLib.idle_add(done, result)

            threading.Thread(target=runner, daemon=True).start()

        def on_power(self, _switch, state):
            if state == self.info.get("powered"):
                return False
            kind = "power-on" if state else "power-off"
            self.set_status("Turning Bluetooth %s..." % (
                "on" if state else "off"))

            def work():
                return action(kind)

            def done(result):
                self._busy = False
                ok, message = result
                self.refresh("" if ok else message, is_error=not ok)
                return False

            self.run_off_thread(work, done)
            return False

        def on_scan(self, _button):
            self.set_status("Scanning for devices...")
            self.scan_button.set_sensitive(False)

            def work():
                return action("scan")

            def done(_result):
                self._busy = False
                self.refresh("Scan finished.")
                return False

            self.run_off_thread(work, done)

        def on_device_action(self, _button, kind, dev):
            self.set_status("%s %s..." % (kind.capitalize(), dev["name"]))

            def work():
                return action(kind, dev["mac"])

            def done(result):
                self._busy = False
                ok, message = result
                self.refresh("" if ok else message, is_error=not ok)
                if ok:
                    self.set_status(message)
                return False

            self.run_off_thread(work, done)

        def on_advanced(self, _button):
            manager = find_program("blueman-manager")
            if manager:
                subprocess.Popen([manager], start_new_session=True)
            else:
                self.set_status(
                    "Blueman is not installed. Install it for pairing codes "
                    "and audio profiles.", error=True)

    window = BluetoothWindow()
    window.connect("destroy", Gtk.main_quit)
    window.show_all()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
