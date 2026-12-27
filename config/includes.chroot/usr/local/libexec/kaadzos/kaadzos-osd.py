#!/usr/bin/env python3
"""KaadzOS volume and brightness popup.

A small black rounded card at the bottom center of the screen. A thin accent
bar fills with the level, the card fades in, holds for about two seconds and
fades out. One process serves every change: `kaadzos-osd` writes a line to a
FIFO in $XDG_RUNTIME_DIR, and this GTK 3 + gtk-layer-shell window reads it.

The window sits on the overlay layer, takes no keyboard focus and sets an
empty input region, so it never eats a click. The accent is read from
~/.config/kaadzos/theme.conf on every show, so a colour change is live.
"""
import os
import signal
import sys

RUNTIME_DIR = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
FIFO = os.path.join(RUNTIME_DIR, "kaadzos-osd.fifo")
PIDFILE = os.path.join(RUNTIME_DIR, "kaadzos-osd.pid")
READYFILE = os.path.join(RUNTIME_DIR, "kaadzos-osd.ready")
ACCENTS = {
    "white": "#ffffff",
    "green": "#22c55e",
    "yellow": "#eab308",
    "orange": "#f97316",
    "blue": "#3b82f6",
}
HOLD_MS = 2000
FADE_MS = 220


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


def parse_command(line):
    """Return (kind, level) for a valid FIFO line, or None."""
    parts = (line or "").split()
    if len(parts) != 2 or parts[0] not in ("volume", "brightness"):
        return None
    try:
        level = int(parts[1])
    except ValueError:
        return None
    if level < 0 or level > 100:
        return None
    return parts[0], level


def rounded_rect(cr, x, y, width, height, radius):
    import math
    radius = min(radius, width / 2.0, height / 2.0)
    cr.new_sub_path()
    cr.arc(x + width - radius, y + radius, radius, -math.pi / 2, 0)
    cr.arc(x + width - radius, y + height - radius, radius, 0, math.pi / 2)
    cr.arc(x + radius, y + height - radius, radius, math.pi / 2, math.pi)
    cr.arc(x + radius, y + radius, radius, math.pi, 3 * math.pi / 2)
    cr.close_path()


def draw_bar(cr, width, height, level, accent):
    """Draw the thin track and the accent fill."""
    import cairo
    cr.save()
    cr.set_operator(cairo.OPERATOR_CLEAR)
    cr.paint()
    cr.restore()
    rounded_rect(cr, 0, 0, width, height, height / 2.0)
    cr.set_source_rgb(0.12, 0.12, 0.12)
    cr.fill()
    fill = width * max(0, min(100, level)) / 100.0
    if fill > 0:
        fill = max(fill, height)
        rounded_rect(cr, 0, 0, fill, height, height / 2.0)
        cr.set_source_rgb(*(int(accent[i:i + 2], 16) / 255.0
                           for i in (1, 3, 5)))
        cr.fill()


def css():
    return """
window { background-color: transparent; }
#osd-box {
    background-color: #000000;
    border: 1px solid #1f1f1f;
    border-radius: 14px;
    padding: 12px 16px;
}
#osd-label {
    color: #ffffff;
    font-family: "Inter Tight", "DejaVu Sans";
    font-size: 15px;
    font-weight: 600;
}
"""


class Osd:
    def __init__(self, Gtk, GtkLayerShell, Gdk, cairo):
        self.Gtk = Gtk
        self.cairo = cairo
        self.fd = None
        self.buffer = ""
        self.level = 0
        self.accent = accent_hex()
        self.anim_id = 0
        self.hold_id = 0
        self.anim_target = 0.0
        self.anim_done = None

        window = Gtk.Window()
        window.set_title("kaadzos-osd")
        window.set_decorated(False)
        window.set_resizable(False)
        window.set_skip_taskbar_hint(True)
        window.set_skip_pager_hint(True)
        window.set_accept_focus(False)
        window.set_app_paintable(True)
        screen = window.get_screen()
        if screen is not None:
            visual = screen.get_rgba_visual()
            if visual is not None:
                window.set_visual(visual)
        self.window = window

        GtkLayerShell.init_for_window(window)
        GtkLayerShell.set_namespace(window, "kaadzos-osd")
        GtkLayerShell.set_layer(window, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_keyboard_mode(window, GtkLayerShell.KeyboardMode.NONE)
        GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.BOTTOM, True)
        GtkLayerShell.set_margin(window, GtkLayerShell.Edge.BOTTOM, 72)

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        box.set_name("osd-box")
        box.set_size_request(300, 72)
        self.label = Gtk.Label(label="")
        self.label.set_name("osd-label")
        self.label.set_halign(Gtk.Align.START)
        self.bar = Gtk.DrawingArea()
        self.bar.set_size_request(268, 4)
        self.bar.connect("draw", self.on_draw)
        box.pack_start(self.label, False, False, 0)
        box.pack_start(self.bar, False, False, 0)
        window.add(box)

        provider = Gtk.CssProvider()
        provider.load_from_data(css().encode("utf-8"))
        if screen is not None:
            Gtk.StyleContext.add_provider_for_screen(
                screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        window.connect("map", lambda _w: self.click_through())
        window.realize()
        self.click_through()
        window.show_all()
        window.set_opacity(0.0)
        window.hide()

    def click_through(self):
        try:
            empty = self.cairo.Region(self.cairo.RectangleInt(0, 0, 0, 0))
            self.window.input_shape_combine_region(empty)
        except Exception as exc:  # pragma: no cover - backend dependent
            print("kaadzos-osd: could not set a click-through window: %s" % exc,
                  file=sys.stderr)

    def on_draw(self, _widget, cr):
        width = self.bar.get_allocated_width()
        height = self.bar.get_allocated_height()
        draw_bar(cr, width, height, self.level, self.accent)
        return False

    def animate(self, target, done=None):
        from gi.repository import GLib
        if self.anim_id:
            GLib.source_remove(self.anim_id)
            self.anim_id = 0
        self.anim_target = target
        self.anim_done = done
        self.anim_id = GLib.timeout_add(16, self.anim_step)

    def anim_step(self):
        from gi.repository import GLib
        current = self.window.get_opacity()
        step = 16.0 / FADE_MS
        if current < self.anim_target:
            current = min(self.anim_target, current + step)
        else:
            current = max(self.anim_target, current - step)
        self.window.set_opacity(current)
        if abs(current - self.anim_target) < 0.001:
            self.anim_id = 0
            if self.anim_target <= 0.0:
                self.window.hide()
            if self.anim_done is not None:
                self.anim_done()
            return False
        return True

    def show_level(self, kind, level):
        from gi.repository import GLib
        self.level = level
        self.accent = accent_hex()
        title = "Volume" if kind == "volume" else "Brightness"
        self.label.set_text("%s  %d%%" % (title, level))
        self.bar.queue_draw()
        if self.hold_id:
            GLib.source_remove(self.hold_id)
            self.hold_id = 0
        self.window.show_all()
        self.window.set_opacity(0.0)
        self.animate(1.0)
        self.hold_id = GLib.timeout_add(HOLD_MS, self.start_fade_out)

    def start_fade_out(self):
        self.hold_id = 0
        self.animate(0.0)
        return False

    def on_fifo(self, _source, _condition):
        try:
            data = os.read(self.fd, 4096)
        except OSError:
            return True
        if not data:
            return True
        self.buffer += data.decode("utf-8", "replace")
        while "\n" in self.buffer:
            line, self.buffer = self.buffer.split("\n", 1)
            parsed = parse_command(line)
            if parsed is not None:
                self.show_level(*parsed)
        return True

    def open_fifo(self):
        from gi.repository import GLib
        for path in (FIFO, PIDFILE, READYFILE):
            try:
                os.unlink(path)
            except OSError:
                pass
        os.mkfifo(FIFO, 0o600)
        self.fd = os.open(FIFO, os.O_RDWR | os.O_NONBLOCK)
        with open(PIDFILE, "w", encoding="utf-8") as handle:
            handle.write(str(os.getpid()))
        with open(READYFILE, "w", encoding="utf-8") as handle:
            handle.write("1")
        GLib.io_add_watch(self.fd, GLib.PRIORITY_DEFAULT,
                          GLib.IO_IN | GLib.IO_HUP, self.on_fifo)

    def quit(self, *_args):
        try:
            if self.fd is not None:
                os.close(self.fd)
        except OSError:
            pass
        for path in (FIFO, PIDFILE, READYFILE):
            try:
                os.unlink(path)
            except OSError:
                pass
        self.Gtk.main_quit()
        return False


def main():
    if not os.environ.get("WAYLAND_DISPLAY"):
        return 0
    try:
        import cairo
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("GtkLayerShell", "0.1")
        from gi.repository import GLib, Gtk, GtkLayerShell
    except (ImportError, ValueError) as exc:
        print("kaadzos-osd: GTK 3 with gtk-layer-shell or cairo is missing: %s"
              % exc, file=sys.stderr)
        return 1
    if not Gtk.init_check(sys.argv)[0]:
        return 0
    osd = Osd(Gtk, GtkLayerShell, None, cairo)
    osd.open_fifo()
    osd.window.connect("destroy", osd.quit)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, osd.quit)
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, osd.quit)
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
