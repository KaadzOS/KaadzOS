#!/usr/bin/env python3
"""KaadzOS desktop shortcuts: Terminal, Files and Browser on the desktop.

Sway draws no desktop icons. This small GTK 3 + gtk-layer-shell client puts
three shortcut tiles on the left of the desktop, on the bottom layer, so an
open window always draws over them and they can never cover a window. It
reserves no space (there is no exclusive zone) and only its tiles take pointer
input, so a click on the wallpaper still reaches the Sway pointer binding that
opens the application menu (`kaadzos-desktop menu`).

A click on a tile starts its application. Sway does not trigger the desktop
pointer binding for a click on a layer surface, so an icon click never opens
the menu at the same time.

Colours come from theme/palette: a true-black desktop with white glyphs, and
the accent the user chose in ~/.config/kaadzos/theme.conf for hover. The
`kaadzos-desktop-app restart` call in kaadzos-accent reloads it after a change.

The GTK import stays inside main(), so the colour, shortcut and CSS helpers
can be tested without a display.
"""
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
""" % {"accent": accent}


def launch(argv):
    """Start one application without blocking this client."""
    try:
        subprocess.Popen(list(argv), start_new_session=True)
    except OSError as exc:
        print("kaadzos desktop: could not start %s: %s" % (argv[0], exc),
              file=sys.stderr)


def main():
    try:
        import gi
        gi.require_version("Gtk", "3.0")
        gi.require_version("GtkLayerShell", "0.1")
        from gi.repository import Gdk, Gtk, GtkLayerShell
    except (ImportError, ValueError) as exc:
        print("kaadzos desktop: GTK 3 with gtk-layer-shell is missing: %s" % exc,
              file=sys.stderr)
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

    window = Gtk.Window()
    window.set_name("kaadzos-icons-window")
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
    GtkLayerShell.set_namespace(window, "kaadzos-desktop-icons")
    # Bottom layer: normal windows are drawn above the tiles, so the icons are
    # always behind an open window and never cover it. No exclusive zone is
    # set, so the shortcuts reserve no space and never move a window.
    GtkLayerShell.set_layer(window, GtkLayerShell.Layer.BOTTOM)
    GtkLayerShell.set_keyboard_mode(window, GtkLayerShell.KeyboardMode.NONE)
    GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.LEFT, True)
    GtkLayerShell.set_anchor(window, GtkLayerShell.Edge.TOP, True)
    # Left side, below the top bar and far above the bottom dock and clock.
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
    window.show_all()

    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
