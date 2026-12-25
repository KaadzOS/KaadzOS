#!/usr/bin/env python3
"""KaadzOS desktop elements: dock, clock and shortcuts.

Sway draws no dock and no desktop icons, so one GTK 3 + gtk-layer-shell process
provides the three pieces that make an empty workspace useful:

  * a dock on the bottom edge with terminal, files, browser, settings and the
    control centre,
  * a clock and date in the bottom-right corner,
  * three shortcut buttons (terminal, files, browser) on the left edge.

Only the areas that hold a widget take pointer input. The wallpaper stays free,
so the Sway binding from kaadzos-desktop still opens the app menu on a click
there. The dock is a top-layer surface with an exclusive zone, so Sway shrinks
windows below it and the dock never covers a window. The clock and the
shortcuts are on the bottom layer, so a window hides them.

Colours are the true-black AMOLED surfaces from theme/palette plus the user's
accent from ~/.config/kaadzos/theme.conf; kaadzos-accent restarts this process
after a change, so the new colour shows at once.

The module keeps its GTK import inside main(), so the colour, text and CSS
helpers can be imported and tested without a display.
"""
import os
import re
import subprocess
import sys
import time

ACCENT_DEFAULT = "#ffffff"
ACCENT_RE = re.compile(r"^#[0-9a-fA-F]{6}$")

# name, label (Font Awesome glyph + text), command
DOCK_APPS = (
    ("Terminal", "\uf120  Terminal", ("foot",)),
    ("Files", "\uf07b  Files", ("thunar",)),
    ("Browser", "\uf0ac  Browser", ("epiphany",)),
    ("Settings", "\uf013  Settings", ("kaadzos-settings",)),
    ("Control Centre", "\uf1de  Control", ("kaadzos-control",)),
)

# The first three dock entries double as the desktop shortcuts.
SHORTCUT_COUNT = 3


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
                if line.startswith("accent_hex="):
                    value = line.split("=", 1)[1].strip()
                    if ACCENT_RE.match(value):
                        return value.lower()
    except OSError:
        pass
    return ACCENT_DEFAULT


def time_text(now=None):
    return time.strftime("%H:%M", now)


def date_text(now=None):
    return time.strftime("%a %d %B", now)


def css(accent):
    """The stylesheet for every element, with the accent substituted in."""
    return """
window { background-color: transparent; }
#kaadzos-dock, #kaadzos-shortcuts {
    background-color: %(surface)s;
    border: 1px solid %(border)s;
    border-radius: 14px;
    padding: 6px;
}
#kaadzos-clock {
    background-color: transparent;
    padding: 6px 10px;
}
#kaadzos-clock-accent { background-color: %(accent)s; }
#kaadzos-clock-time {
    color: %(fg)s;
    font-size: 40px;
    font-weight: 600;
}
#kaadzos-clock-date { color: %(muted)s; font-size: 13px; }
button {
    background-image: none;
    background-color: %(bg)s;
    color: %(fg)s;
    border: 1px solid %(border)s;
    border-radius: 10px;
    padding: 8px 12px;
    font-size: 12px;
}
button:hover { color: %(accent)s; border-color: %(accent)s; }
button:active { background-color: %(surface)s; color: %(accent)s; }
* { font-family: "FontAwesome", "%(font)s", "DejaVu Sans"; }
""" % {
        "surface": "#0a0a0a",
        "border": "#292929",
        "bg": "#000000",
        "fg": "#ffffff",
        "muted": "#8a8a8a",
        "accent": accent,
        "font": "Inter Tight",
    }


def main():
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("GtkLayerShell", "0.1")
        from gi.repository import Gdk, GLib, Gtk, GtkLayerShell
    except (ImportError, ValueError) as exc:
        print("kaadzos desktop: GTK 3 with gtk-layer-shell is missing: %s" % exc,
              file=sys.stderr)
        return 1

    if not os.environ.get("WAYLAND_DISPLAY"):
        print("kaadzos desktop: no Wayland display, nothing to draw.",
              file=sys.stderr)
        return 0

    # GTK 3 does not always initialise itself on the first widget under
    # PyGObject, and gtk-layer-shell refuses a window on an unopened display.
    # init_check returns (ok, argv) on some PyGObject versions and a plain bool
    # on others, so accept both.
    initialised = Gtk.init_check()
    if isinstance(initialised, tuple):
        initialised = initialised[0]
    if not initialised:
        print("kaadzos desktop: the Wayland display could not be opened.",
              file=sys.stderr)
        return 1

    accent = accent_hex()

    provider = Gtk.CssProvider()
    provider.load_from_data(css(accent).encode("utf-8"))
    screen = Gdk.Screen.get_default()
    if screen is not None:
        Gtk.StyleContext.add_provider_for_screen(
            screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

    def launch(argv):
        try:
            subprocess.Popen(list(argv), start_new_session=True)
        except OSError as exc:
            print("kaadzos desktop: could not start %s: %s" % (argv[0], exc),
                  file=sys.stderr)

    def layer_window(layer, name):
        window = Gtk.Window()
        window.set_name(name)
        window.set_decorated(False)
        window.set_resizable(False)
        window.set_skip_taskbar_hint(True)
        window.set_skip_pager_hint(True)
        window_screen = window.get_screen()
        if window_screen is not None:
            visual = window_screen.get_rgba_visual()
            if visual is not None:
                window.set_visual(visual)
        window.set_app_paintable(True)
        GtkLayerShell.init_for_window(window)
        GtkLayerShell.set_namespace(window, "kaadzos-desktop")
        GtkLayerShell.set_layer(window, layer)
        GtkLayerShell.set_keyboard_mode(window, GtkLayerShell.KeyboardMode.NONE)
        return window

    def make_button(app, name):
        title, label, argv = app
        button = Gtk.Button()
        button.set_name(name)
        button.add(Gtk.Label(label=label))
        button.set_tooltip_text(title)
        button.connect("clicked", lambda _widget, cmd=argv: launch(cmd))
        return button

    # Dock: a small centred pill on the bottom edge. The exclusive zone makes
    # Sway keep tiled windows above it, so the dock covers no window.
    dock = layer_window(GtkLayerShell.Layer.TOP, "kaadzos-dock-window")
    GtkLayerShell.set_anchor(dock, GtkLayerShell.Edge.BOTTOM, True)
    GtkLayerShell.set_margin(dock, GtkLayerShell.Edge.BOTTOM, 10)
    GtkLayerShell.auto_exclusive_zone_enable(dock)
    dock_box = Gtk.Box(spacing=4)
    dock_box.set_name("kaadzos-dock")
    for app in DOCK_APPS:
        dock_box.pack_start(make_button(app, "kaadzos-dock-button"), False, False, 0)
    dock.add(dock_box)
    dock.show_all()

    # Clock and date, bottom right, clear of the dock strip. A left click opens
    # the same app menu as the wallpaper, so the corner stays consistent.
    clock = layer_window(GtkLayerShell.Layer.BOTTOM, "kaadzos-clock-window")
    GtkLayerShell.set_anchor(clock, GtkLayerShell.Edge.BOTTOM, True)
    GtkLayerShell.set_anchor(clock, GtkLayerShell.Edge.RIGHT, True)
    GtkLayerShell.set_margin(clock, GtkLayerShell.Edge.RIGHT, 48)
    GtkLayerShell.set_margin(clock, GtkLayerShell.Edge.BOTTOM, 92)

    clock_box = Gtk.EventBox()
    clock_box.set_name("kaadzos-clock")

    def clock_clicked(_widget, event):
        if event.button != 1:
            return False
        launch(("kaadzos-desktop", "menu"))
        return True

    clock_box.add_events(Gdk.EventMask.BUTTON_PRESS_MASK)
    clock_box.connect("button-press-event", clock_clicked)

    strip = Gtk.Box()
    strip.set_name("kaadzos-clock-accent")
    strip.set_size_request(46, 2)
    strip.set_halign(Gtk.Align.START)
    date_label = Gtk.Label(label=date_text())
    date_label.set_name("kaadzos-clock-date")
    date_label.set_halign(Gtk.Align.START)
    time_label = Gtk.Label(label=time_text())
    time_label.set_name("kaadzos-clock-time")
    time_label.set_halign(Gtk.Align.START)

    clock_stack = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
    for widget in (strip, date_label, time_label):
        clock_stack.pack_start(widget, False, False, 0)
    clock_box.add(clock_stack)
    clock.add(clock_box)
    clock.show_all()

    def tick():
        time_label.set_text(time_text())
        date_label.set_text(date_text())
        return True

    GLib.timeout_add_seconds(10, tick)

    # Shortcuts on the left, below the bar and above the dock.
    shelf = layer_window(GtkLayerShell.Layer.BOTTOM, "kaadzos-shortcuts-window")
    GtkLayerShell.set_anchor(shelf, GtkLayerShell.Edge.LEFT, True)
    GtkLayerShell.set_anchor(shelf, GtkLayerShell.Edge.TOP, True)
    GtkLayerShell.set_margin(shelf, GtkLayerShell.Edge.LEFT, 36)
    GtkLayerShell.set_margin(shelf, GtkLayerShell.Edge.TOP, 64)
    shelf_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
    shelf_box.set_name("kaadzos-shortcuts")
    for app in DOCK_APPS[:SHORTCUT_COUNT]:
        shelf_box.pack_start(make_button(app, "kaadzos-shortcut"), False, False, 0)
    shelf.add(shelf_box)
    shelf.show_all()

    Gtk.main()
    return 0


if __name__ == "__main__":
    try:
        status = main()
    except Exception:  # noqa: BLE001 - any failure must reach the log file
        import traceback
        traceback.print_exc()
        status = 1
    sys.exit(status)
