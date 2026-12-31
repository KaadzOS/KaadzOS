#!/usr/bin/env python3
"""KaadzOS Wi-Fi & Network: a plain GTK 3 front end over NetworkManager.

This replaces the zenity Wi-Fi list as the user-facing network window. It is
the same house style as kaadzos-gui.py: true black, Inter Tight, white text and
the accent from ~/.config/kaadzos/theme.conf, with plain GTK 3 and no new
package. `kaadzos-network` opens it for the normal entry points (Waybar, the
Super+N binding, Settings, the Control Centre and the desktop entry); the
installer preflight, status dialog, radio toggle and advanced editor stay in
the shell helper.

Every nmcli call is bounded with a timeout and values are passed as argv, never
through a shell. The parsing helpers are plain Python so the tests can check
them with a fake nmcli and no display.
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
NMCLI = "nmcli"


def config_home():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.join(
        os.path.expanduser("~"), ".config")


def accent_hex(path=None):
    """Return the user's accent as #rrggbb, or the white default."""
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
#group row:hover { background-color: #141414; }
#group row.selected { background-color: #141414; }
#group row.selected .net-name { color: %(accent)s; }
.net-name { font-weight: 600; }
.net-detail { color: #8c8c8c; font-size: 13px; }
.net-signal { color: #b3b3b3; font-size: 13px; }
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
entry {
    background-color: #141414;
    background-image: none;
    border: 1px solid #262626;
    border-radius: 8px;
    color: #ffffff;
    padding: 6px 10px;
}
entry:focus { border-color: %(accent)s; }
scrollbar slider {
    background-color: rgba(255, 255, 255, 0.22);
    border: none;
    min-width: 4px;
    min-height: 4px;
}
""" % {"accent": accent}


def nm(args, timeout=10):
    """Run one nmcli call. Returns (returncode, stdout, stderr)."""
    env = dict(os.environ)
    env["LC_ALL"] = "C"
    try:
        result = subprocess.run(
            [NMCLI] + list(args), capture_output=True, text=True,
            timeout=timeout, env=env)
    except FileNotFoundError:
        return 127, "", "NetworkManager (nmcli) is not installed."
    except subprocess.TimeoutExpired:
        return 124, "", "NetworkManager did not answer."
    except OSError as exc:
        return 1, "", str(exc)
    return result.returncode, result.stdout, result.stderr


def has_nmcli():
    for directory in os.environ.get("PATH", "").split(os.pathsep):
        if directory and os.access(os.path.join(directory, NMCLI), os.X_OK):
            return True
    return False


def wifi_device():
    rc, out, _err = nm(["-g", "DEVICE,TYPE", "device", "status"])
    if rc != 0:
        return ""
    for line in out.splitlines():
        parts = line.strip().split(":")
        if len(parts) >= 2 and parts[1] == "wifi" and parts[0]:
            return parts[0]
    return ""


def general(field):
    rc, out, _err = nm(["-g", field, "general"])
    if rc != 0:
        return ""
    return out.strip().splitlines()[0].strip() if out.strip() else ""


def wifi_radio():
    return general("WIFI")


def nm_state():
    return general("STATE")


def active_summary():
    rc, out, _err = nm(["-g", "NAME,TYPE", "connection", "show", "--active"])
    if rc != 0:
        return ""
    for line in out.splitlines():
        if line.strip():
            return line.strip()
    return ""


def parse_wifi_list(text):
    """Parse `nmcli -m multiline -f IN-USE,SSID,SIGNAL,SECURITY`."""
    networks = {}
    order = []
    record = {}

    def flush():
        ssid = record.get("SSID", "")
        if (not ssid or ssid == "--" or ssid.startswith("-")
                or any(ord(ch) < 32 or ord(ch) == 127 for ch in ssid)):
            record.clear()
            return
        try:
            signal = int(float(record.get("SIGNAL", "0") or 0))
        except ValueError:
            signal = 0
        security = record.get("SECURITY", "").strip()
        in_use = record.get("IN-USE", "").strip() == "*"
        old = networks.get(ssid)
        if old is None:
            networks[ssid] = {"ssid": ssid, "signal": signal,
                              "security": security, "in_use": in_use}
            order.append(ssid)
        else:
            if in_use:
                old["in_use"] = True
            if signal > old["signal"]:
                old["signal"] = signal
                old["security"] = security
        record.clear()

    for line in text.splitlines():
        if not line.strip():
            flush()
            continue
        key, _sep, value = line.partition(":")
        if key in ("IN-USE", "SSID", "SIGNAL", "SECURITY"):
            record[key] = value.strip()
    flush()
    result = [networks[ssid] for ssid in order]
    result.sort(key=lambda net: (0 if net["in_use"] else 1, -net["signal"]))
    return result


def list_wifi(dev):
    """Return the sorted, deduplicated nearby Wi-Fi list."""
    rc, out, _err = nm(["-m", "multiline", "-f", "IN-USE,SSID,SIGNAL,SECURITY",
                        "device", "wifi", "list", "ifname", dev], timeout=20)
    if rc != 0:
        return None
    return parse_wifi_list(out)


def rescan(dev):
    nm(["device", "wifi", "rescan", "ifname", dev], timeout=8)


def is_open(security):
    return security in ("", "-", "--", "none", "Open", "open", "OWE", "owe")


def is_enterprise(security):
    return any(token in security for token in ("802.1X", "EAP", "Enterprise"))


def valid_ssid(ssid):
    return bool(ssid) and not ssid.startswith("-") and not any(
        ord(ch) < 32 or ord(ch) == 127 for ch in ssid)


def connect(dev, ssid, password="", hidden=False):
    """Connect to one network. Returns (ok, message)."""
    if not valid_ssid(ssid):
        return False, "That network name is not valid."
    args = ["device", "wifi", "connect", ssid]
    if password:
        args += ["password", password]
    if hidden:
        args += ["hidden", "yes"]
    args += ["ifname", dev]
    rc, out, err = nm(args, timeout=60)
    if rc == 0:
        return True, "Connected to %s." % ssid
    if rc == 124:
        return False, "The connection timed out."
    message = (err or out or "").strip().splitlines()
    message = " ".join(line.strip() for line in message[:6]).strip()
    if not message:
        message = "NetworkManager could not connect."
    return False, "Could not connect to %s.\n%s" % (ssid, message)


def disconnect(dev):
    rc, out, err = nm(["device", "disconnect", dev], timeout=15)
    if rc == 0:
        return True, "Disconnected."
    return False, (err or out or "Could not disconnect.").strip()


def probe():
    """State for --list and the window: adapter, radio, state, networks."""
    info = {
        "nmcli": has_nmcli(),
        "device": "",
        "radio": "",
        "state": "",
        "active": "",
        "networks": [],
        "error": "",
    }
    if not info["nmcli"]:
        info["error"] = "NetworkManager (nmcli) is not installed."
        return info
    info["device"] = wifi_device()
    info["radio"] = wifi_radio()
    info["state"] = nm_state()
    info["active"] = active_summary()
    if info["device"] and info["radio"] == "enabled":
        nets = list_wifi(info["device"])
        if nets is None:
            info["error"] = "Could not scan for Wi-Fi networks."
        else:
            info["networks"] = nets
    elif not info["device"]:
        info["error"] = "No Wi-Fi adapter was found."
    elif info["radio"] == "disabled":
        info["error"] = "Wi-Fi is turned off."
    else:
        info["error"] = "Wi-Fi is unavailable. Check the adapter and rfkill."
    return info


def print_list():
    info = probe()
    print("nmcli=%s" % ("yes" if info["nmcli"] else "no"))
    print("device=%s" % info["device"])
    print("radio=%s" % info["radio"])
    print("state=%s" % info["state"])
    print("active=%s" % info["active"])
    if info["error"]:
        print("error=%s" % info["error"].replace("\n", " "))
    for net in info["networks"]:
        security = "Open" if is_open(net["security"]) else net["security"]
        print("net=%s\t%s%%\t%s\t%s" % (
            "connected" if net["in_use"] else "nearby",
            net["signal"], security, net["ssid"]))
    return 0


def main(argv):
    if "--list" in argv:
        return print_list()

    try:
        import gi
        gi.require_version("Gtk", "3.0")
        from gi.repository import GLib, Gtk
    except (ImportError, ValueError) as exc:
        print("kaadzos-network: GTK 3 with python3-gi is missing: %s" % exc,
              file=sys.stderr)
        return 1

    check = Gtk.init_check(sys.argv)
    if not check[0]:
        print("kaadzos-network: no display, nothing to draw.", file=sys.stderr)
        return 0

    GLib.set_prgname("kaadzos-network")

    class NetworkWindow(Gtk.Window):
        def __init__(self):
            Gtk.Window.__init__(self)
            self.set_title("Wi-Fi & Network")
            self.set_default_size(680, 640)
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
            title_label = Gtk.Label(label="Wi-Fi & Network")
            title_label.get_style_context().add_class("title")
            header.set_custom_title(title_label)
            self.set_titlebar(header)

            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
            box.set_border_width(24)
            self.add(box)

            heading = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            title = Gtk.Label(label="Wi-Fi & Network", xalign=0)
            title.set_name("page-title")
            self.subtitle = Gtk.Label(label="", xalign=0)
            self.subtitle.set_name("page-subtitle")
            heading.pack_start(title, False, False, 0)
            heading.pack_start(self.subtitle, False, False, 0)
            box.pack_start(heading, False, False, 0)

            actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            self.rescan_button = Gtk.Button(label="Rescan")
            self.rescan_button.connect("clicked", self.on_rescan)
            self.disconnect_button = Gtk.Button(label="Disconnect")
            self.disconnect_button.connect("clicked", self.on_disconnect)
            advanced = Gtk.Button(label="Advanced")
            advanced.set_tooltip_text(
                "Static address, VPN, hidden and enterprise networks")
            advanced.connect("clicked", self.on_advanced)
            actions.pack_start(self.rescan_button, False, False, 0)
            actions.pack_start(self.disconnect_button, False, False, 0)
            actions.pack_end(advanced, False, False, 0)
            box.pack_start(actions, False, False, 0)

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

        def show_info(self, info, message=""):
            for child in self.group.get_children():
                self.group.remove(child)
            self.info = info
            radio = info["radio"] or "unavailable"
            active = info["active"] or "none"
            self.subtitle.set_text("Wi-Fi: %s    Connected: %s" % (
                radio, active))
            self.rescan_button.set_sensitive(
                bool(info["device"]) and info["radio"] == "enabled")
            self.disconnect_button.set_sensitive(bool(info["device"]))
            if message:
                self.set_status(message, error=True)
            elif info["error"]:
                self.set_status(info["error"], error=True)
            else:
                self.set_status(
                    "Select a network to connect.", error=False)
            if not info["networks"]:
                row = Gtk.ListBoxRow()
                row.set_activatable(False)
                empty = Gtk.Label(label="No networks found.", xalign=0)
                empty.get_style_context().add_class("net-detail")
                row.add(empty)
                self.group.add(row)
            for net in info["networks"]:
                self.group.add(self.network_row(net))
            self.group.show_all()

        def network_row(self, net):
            row = Gtk.ListBoxRow()
            row.set_activatable(True)
            line = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=14)
            text = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            name = Gtk.Label(label=net["ssid"], xalign=0)
            name.get_style_context().add_class("net-name")
            security = "Open" if is_open(net["security"]) else net["security"]
            detail = Gtk.Label(label=security, xalign=0)
            detail.get_style_context().add_class("net-detail")
            text.pack_start(name, False, False, 0)
            text.pack_start(detail, False, False, 0)
            line.pack_start(text, True, True, 0)
            if net["in_use"]:
                marker = Gtk.Label(label="Connected", xalign=1)
                marker.get_style_context().add_class("net-detail")
                line.pack_start(marker, False, False, 0)
                row.get_style_context().add_class("selected")
            signal = Gtk.Label(label="%d%%" % net["signal"], xalign=1)
            signal.get_style_context().add_class("net-signal")
            line.pack_start(signal, False, False, 0)
            row.add(line)
            row.connect("activated", self.on_network, net)
            return row

        def refresh(self, message=""):
            self.show_info(probe(), message)

        def run_off_thread(self, work, done):
            if self._busy:
                return
            self._busy = True

            def runner():
                result = work()
                GLib.idle_add(done, result)

            threading.Thread(target=runner, daemon=True).start()

        def on_rescan(self, _button):
            dev = self.info.get("device", "")
            if not dev:
                return
            self.set_status("Looking for Wi-Fi networks...")
            self.rescan_button.set_sensitive(False)

            def work():
                rescan(dev)
                return None

            def done(_result):
                self._busy = False
                self.refresh()
                return False

            self.run_off_thread(work, done)

        def on_disconnect(self, _button):
            dev = self.info.get("device", "")
            if not dev:
                return
            self.set_status("Disconnecting...")
            self.disconnect_button.set_sensitive(False)

            def work():
                return disconnect(dev)

            def done(result):
                self._busy = False
                ok, message = result
                self.refresh(message if not ok else "Disconnected.")
                return False

            self.run_off_thread(work, done)

        def on_network(self, _row, net):
            if self._busy:
                return
            if net["in_use"]:
                self.set_status("Already connected to %s." % net["ssid"])
                return
            if is_enterprise(net["security"]):
                self.set_status(
                    "This network uses enterprise authentication. "
                    "Use Advanced.", error=True)
                return
            password = ""
            if not is_open(net["security"]):
                password = self.ask_password(net["ssid"])
                if password is None:
                    return
                if not password:
                    self.set_status(
                        "A password is required for %s." % net["ssid"],
                        error=True)
                    return
            self.connect_async(net["ssid"], password)

        def ask_password(self, ssid):
            dialog = Gtk.Dialog(
                title="Wi-Fi password", transient_for=self, modal=True)
            dialog.add_buttons("Cancel", Gtk.ResponseType.CANCEL,
                               "Connect", Gtk.ResponseType.OK)
            dialog.set_default_response(Gtk.ResponseType.OK)
            area = dialog.get_content_area()
            area.set_spacing(10)
            area.set_border_width(18)
            label = Gtk.Label(
                label="Enter the password for %s." % ssid, xalign=0)
            entry = Gtk.Entry()
            entry.set_visibility(False)
            entry.set_activates_default(True)
            area.pack_start(label, False, False, 0)
            area.pack_start(entry, False, False, 0)
            dialog.show_all()
            response = dialog.run()
            value = entry.get_text()
            dialog.destroy()
            if response != Gtk.ResponseType.OK:
                return None
            return value

        def connect_async(self, ssid, password, hidden=False):
            dev = self.info.get("device", "")
            if not dev:
                return
            self.set_status("Connecting to %s..." % ssid)
            self.rescan_button.set_sensitive(False)
            self.disconnect_button.set_sensitive(False)

            def work():
                return connect(dev, ssid, password, hidden)

            def done(result):
                self._busy = False
                ok, message = result
                self.refresh("" if ok else message)
                if ok:
                    self.set_status(message)
                return False

            self.run_off_thread(work, done)

        def on_advanced(self, _button):
            editor = None
            for directory in os.environ.get("PATH", "").split(os.pathsep):
                candidate = os.path.join(directory, "nm-connection-editor")
                if directory and os.access(candidate, os.X_OK):
                    editor = candidate
                    break
            if editor:
                subprocess.Popen([editor], start_new_session=True)
            else:
                self.set_status(
                    "The advanced connection editor is not installed.",
                    error=True)

    window = NetworkWindow()
    window.connect("destroy", Gtk.main_quit)
    window.show_all()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
