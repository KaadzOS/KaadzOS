#!/usr/bin/env python3
"""KaadzOS desktop layer: shortcut icons and the centered analog clock.

Sway draws no desktop icons and no clock. This small GTK 3 + gtk-layer-shell
client draws both on the desktop:

* Terminal, Files and Browser as fixed shortcut tiles on the left.
* A thin analog clock in the middle, with a small lowercase date below it.

Both windows are on the bottom layer, so an open window always draws over
them. The icon window only covers its tile column, and the clock window sets
an empty input region, so neither window takes a click away from the desktop.

Colours come from theme/palette: a true-black desktop, white hour marks, white
date text, and the accent the user chose in ~/.config/kaadzos/theme.conf for
the three hands and the center dot. `kaadzos-accent` restarts this client, so
the new colour appears at once.

The GTK and cairo imports stay inside main(), so the colour, shortcut, clock
angle and CSS helpers can be tested without a display.
"""
import datetime
import math
import os
import re
import subprocess
import sys

# The five accent names from kaadzos-accent. The default is white.
ACCENTS = {
    "white": "#ffffff",
    "green": "#22c55e",
    "yellow": "#eab308",
    "orange": "#f97316",
    "blue": "#3b82f6",
}
ACCENT_RE = re.compile(r"^#[0-9a-fA-F]{6}$")

CLOCK_DIAMETER = 236

# title, Font Awesome glyph, command
SHORTCUTS = (
    ("Terminal", "\uf120", ("foot",)),
    ("Files", "\uf07b", ("thunar",)),
    ("Browser", "\uf0ac", ("epiphany",)),
)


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


def desktop_clock_enabled(path=None):
    """Return False only when settings.conf asks for no desktop clock.

    The key is `desktop_clock` in ~/.config/kaadzos/settings.conf and the
    default is on, so a missing file or key keeps the clock. Settings ->
    Appearance writes it through `kaadzos-settings desktop-clock`.
    """
    if path is None:
        path = os.path.join(config_home(), "kaadzos", "settings.conf")
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                if line.startswith("desktop_clock="):
                    value = line.split("=", 1)[1].strip().lower()
                    return value != "off"
    except OSError:
        pass
    return True


def css(accent):
    """Stylesheet for the tile column, with the accent substituted in."""
    if not ACCENT_RE.match(accent or ""):
        accent = ACCENTS["white"]
    return """
window { background-color: transparent; }
#kaadzos-shortcuts { background-color: transparent; }
* {
    font-family: "FontAwesome", "Inter Tight", "DejaVu Sans";
    font-size: 20px;
}
button {
    background-image: none;
    background-color: transparent;
    color: #ffffff;
    border: 1px solid transparent;
    border-radius: 8px;
    padding: 0;
    min-width: 48px;
    min-height: 48px;
}
button:hover { color: %(accent)s; border-color: %(accent)s; }
button:active {
    color: %(accent)s;
    border-color: %(accent)s;
    background-color: #0a0a0a;
}
#kaadzos-clock {
    background-color: transparent;
    font-family: "Inter Tight", "DejaVu Sans";
}
#clock-date {
    color: #b3b3b3;
    font-family: "Inter Tight", "DejaVu Sans";
    font-size: 12px;
    letter-spacing: 0.10em;
}
""" % {"accent": accent}


def clock_angles(now):
    """Return (hour, minute, second) radians from 12 o'clock, clockwise."""
    seconds = now.second + now.microsecond / 1000000.0
    minutes = now.minute + seconds / 60.0
    hours = (now.hour % 12) + minutes / 60.0
    return (
        hours * math.pi / 6.0,
        minutes * math.pi / 30.0,
        seconds * math.pi / 30.0,
    )


def draw_clock(cr, size, accent, now):
    """Draw the clock face and hands on a cairo context."""
    import cairo

    # The window is transparent, so clear the previous frame first.
    cr.save()
    cr.set_operator(cairo.OPERATOR_CLEAR)
    cr.paint()
    cr.restore()

    if not ACCENT_RE.match(accent or ""):
        accent = ACCENTS["white"]
    accent_rgb = tuple(int(accent[i:i + 2], 16) / 255.0
                       for i in (1, 3, 5))
    centre = size / 2.0
    radius = size * 0.44

    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_source_rgba(1.0, 1.0, 1.0, 0.82)
    cr.set_line_width(1.4)
    for index in range(12):
        angle = index * math.pi / 6.0
        inner = radius * (0.80 if index % 3 == 0 else 0.86)
        outer = radius * 0.96
        cr.move_to(centre + math.sin(angle) * inner,
                   centre - math.cos(angle) * inner)
        cr.line_to(centre + math.sin(angle) * outer,
                   centre - math.cos(angle) * outer)
        cr.stroke()

    hour_angle, minute_angle, second_angle = clock_angles(now)
    hands = (
        (hour_angle, 0.48, 2.4),
        (minute_angle, 0.70, 1.7),
        (second_angle, 0.78, 1.0),
    )
    cr.set_source_rgb(*accent_rgb)
    for angle, length, width in hands:
        cr.set_line_width(width)
        cr.move_to(centre, centre)
        cr.line_to(centre + math.sin(angle) * radius * length,
                   centre - math.cos(angle) * radius * length)
        cr.stroke()

    cr.set_source_rgb(*accent_rgb)
    cr.arc(centre, centre, 3.2, 0, 2 * math.pi)
    cr.fill()


def launch(argv):
    """Start one application without blocking this client."""
    try:
        subprocess.Popen(list(argv), start_new_session=True)
    except OSError as exc:
        print("kaadzos desktop: could not start %s: %s" % (argv[0], exc),
              file=sys.stderr)


def transparent_window(Gtk, title):
    """Make a decorated-free transparent top-level window."""
    window = Gtk.Window()
    window.set_title(title)
    window.set_decorated(False)
    window.set_resizable(False)
    window.set_skip_taskbar_hint(True)
    window.set_skip_pager_hint(True)
    screen = window.get_screen()
    if screen is not None:
        visual = screen.get_rgba_visual()
        if visual is not None:
            window.set_visual(visual)
    window.set_app_paintable(True)
    window.set_accept_focus(False)
    return window


def make_click_through(window, cairo):
    """Set an empty input region so the clock never keeps a click.

    GTK 3 applies a widget input region through its GdkWindow, and the Wayland
    backend may ignore it. Setting both, and again after every map and resize,
    is what keeps the middle of the desktop clickable. build_clock also opens
    the app menu when a click still reaches the clock, so the middle always
    opens fuzzel.
    """
    try:
        empty = cairo.Region(cairo.RectangleInt(0, 0, 0, 0))
    except Exception as exc:  # pragma: no cover - depends on the GDK backend
        print("kaadzos desktop: could not make the clock click-through: %s" % exc,
              file=sys.stderr)
        return False
    applied = False
    try:
        window.input_shape_combine_region(empty)
        applied = True
    except Exception:
        pass
    gdk_window = window.get_window()
    if gdk_window is not None:
        try:
            gdk_window.input_shape_combine_region(empty)
            applied = True
        except Exception:
            pass
    return applied


def build_icons(Gtk, GtkLayerShell, Gdk):
    """Build the shortcut column on the left of the desktop."""
    window = transparent_window(Gtk, "kaadzos-desktop-icons")
    window.set_name("kaadzos-icons-window")
    GtkLayerShell.init_for_window(window)
    GtkLayerShell.set_namespace(window, "kaadzos-desktop-icons")
    GtkLayerShell.set_layer(window, GtkLayerShell.Layer.BOTTOM)
    GtkLayerShell.set_keyboard_mode(window, GtkLayerShell.KeyboardMode.NONE)
    GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.LEFT, True)
    GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.TOP, True)
    GtkLayerShell.set_margin(window, GtkLayerShell.Edge.LEFT, 28)
    GtkLayerShell.set_margin(window, GtkLayerShell.Edge.TOP, 64)

    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
    box.set_name("kaadzos-shortcuts")
    for title, glyph, argv in SHORTCUTS:
        button = Gtk.Button()
        button.set_name("kaadzos-shortcut")
        button.set_relief(Gtk.ReliefStyle.NONE)
        button.add(Gtk.Label(label=glyph))
        button.set_tooltip_text(title)
        button.connect("clicked", lambda _widget, cmd=argv: launch(cmd))
        box.pack_start(button, False, False, 0)
    window.add(box)
    return window


def build_clock(Gtk, GtkLayerShell, Gdk, cairo):
    """Build the click-through analog clock in the middle of the desktop."""
    window = transparent_window(Gtk, "kaadzos-desktop-clock")
    window.set_name("kaadzos-clock-window")
    GtkLayerShell.init_for_window(window)
    GtkLayerShell.set_namespace(window, "kaadzos-desktop-clock")
    GtkLayerShell.set_layer(window, GtkLayerShell.Layer.BOTTOM)
    GtkLayerShell.set_keyboard_mode(window, GtkLayerShell.KeyboardMode.NONE)

    box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
    box.set_name("kaadzos-clock")
    drawing = Gtk.DrawingArea()
    drawing.set_size_request(CLOCK_DIAMETER, CLOCK_DIAMETER)
    date = Gtk.Label(label="")
    date.set_name("clock-date")
    date.set_halign(Gtk.Align.CENTER)
    box.pack_start(drawing, False, False, 0)
    box.pack_start(date, False, False, 0)
    window.add(box)

    state = {"accent": accent_hex()}

    def update_date(now):
        text = now.strftime("%a %d %b").lower()
        if date.get_text() != text:
            date.set_text(text)

    def redraw(_widget, cr):
        draw_clock(cr, CLOCK_DIAMETER, state["accent"],
                   datetime.datetime.now())
        return False

    def tick():
        state["accent"] = accent_hex()
        update_date(datetime.datetime.now())
        drawing.queue_draw()
        # Settings -> Appearance writes desktop_clock at once; follow it
        # without a logout.
        if desktop_clock_enabled():
            if not window.get_visible():
                window.show_all()
                make_click_through(window, cairo)
        elif window.get_visible():
            window.hide()
        return True

    def open_menu(_widget, event):
        """A click that still reaches the clock opens the app menu."""
        if event.button != 1:
            return False
        launch(("kaadzos-desktop", "menu"))
        return True

    update_date(datetime.datetime.now())
    drawing.connect("draw", redraw)
    window.connect("button-press-event", open_menu)
    window.connect("map", lambda _w: make_click_through(window, cairo))
    window.connect("size-allocate",
                   lambda _w, _rect: make_click_through(window, cairo))
    window.realize()
    make_click_through(window, cairo)
    from gi.repository import GLib
    GLib.timeout_add_seconds(1, tick)
    return window


def main():
    args = sys.argv[1:]
    if "--self-test" in args:
        try:
            import cairo
        except ImportError as exc:
            print("kaadzos desktop: cairo is missing: %s" % exc, file=sys.stderr)
            return 1
        surface = cairo.ImageSurface(cairo.FORMAT_ARGB32,
                                     CLOCK_DIAMETER, CLOCK_DIAMETER)
        draw_clock(cairo.Context(surface), CLOCK_DIAMETER, "#3b82f6",
                   datetime.datetime(2026, 12, 27, 9, 41, 30))
        print("kaadzos desktop: clock rendered")
        return 0

    try:
        import cairo
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("GtkLayerShell", "0.1")
        from gi.repository import Gdk, Gtk, GtkLayerShell
    except (ImportError, ValueError) as exc:
        print("kaadzos desktop: GTK 3 with gtk-layer-shell or cairo is missing: %s"
              % exc, file=sys.stderr)
        return 1

    if not os.environ.get("WAYLAND_DISPLAY"):
        print("kaadzos desktop: no Wayland display, nothing to draw.",
              file=sys.stderr)
        return 0

    provider = Gtk.CssProvider()
    provider.load_from_data(css(accent_hex()).encode("utf-8"))
    screen = Gdk.Screen.get_default()
    if screen is not None:
        Gtk.StyleContext.add_provider_for_screen(
            screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

    icons = build_icons(Gtk, GtkLayerShell, Gdk)
    clock = build_clock(Gtk, GtkLayerShell, Gdk, cairo)
    icons.connect("destroy", Gtk.main_quit)
    clock.connect("destroy", Gtk.main_quit)
    icons.show_all()
    # The clock starts only when the setting is on; tick follows later changes.
    if desktop_clock_enabled():
        clock.show_all()

    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
