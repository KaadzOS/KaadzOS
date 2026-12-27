#!/usr/bin/env python3
"""Prepare the dimmed lock-screen wallpaper.

Plain swaylock has no way to dim its background image. This helper reads the
wallpaper Sway is using, makes a dim copy in the user's cache, and records the
source path and modification stamp. `kaadzos-lock` passes the copy to swaylock
when it exists and falls back to the original image otherwise, so a missing
cache can never delay or block the lock.

The parser is pure Python, so it can be tested without GTK or cairo.
"""
import argparse
import os
import re
import sys

DEFAULT_CANDIDATES = (
    "/usr/share/backgrounds/kaadzos/wallpapers/01-orbital.png",
    "/usr/share/backgrounds/kaadzos/wallpaper.png",
)
BG_RE = re.compile(r'^output\s+\*\s+bg\s+"((?:\\.|[^"\\])*)"\s+fill\s*$')
SETTING_RE = re.compile(r"^wallpaper=(.*)$")


def config_home():
    return os.environ.get("XDG_CONFIG_HOME") or os.path.join(
        os.path.expanduser("~"), ".config")


def cache_dir():
    return os.environ.get("XDG_CACHE_HOME") or os.path.join(
        os.path.expanduser("~"), ".cache")


def unescape_sway(value):
    return value.replace('\\"', '"').replace("\\\\", "\\")


def read_override(path):
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                match = BG_RE.match(line.rstrip("\n"))
                if match:
                    candidate = unescape_sway(match.group(1))
                    if os.path.isfile(candidate):
                        return candidate
    except OSError:
        pass
    return None


def read_setting(path):
    try:
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                match = SETTING_RE.match(line.rstrip("\n"))
                if match and os.path.isfile(match.group(1)):
                    return match.group(1)
    except OSError:
        pass
    return None


def current_wallpaper(config_root=None):
    """Return the current wallpaper path, or None when none exists."""
    home = config_root or config_home()
    override = os.path.join(home, "sway", "config.d", "10-wallpaper.conf")
    found = read_override(override)
    if found:
        return found
    found = read_setting(os.path.join(home, "kaadzos", "settings.conf"))
    if found:
        return found
    for candidate in DEFAULT_CANDIDATES:
        if os.path.isfile(candidate):
            return candidate
    return None


def cache_paths():
    root = os.path.join(cache_dir(), "kaadzos")
    return (os.path.join(root, "lock-wallpaper.png"),
            os.path.join(root, "lock-wallpaper.src"))


def cache_is_fresh():
    """Return the cached image only when it still matches the wallpaper."""
    source = current_wallpaper()
    if not source:
        return None
    image, stamp = cache_paths()
    try:
        stat = os.stat(source)
        with open(stamp, encoding="utf-8") as handle:
            value = handle.read()
    except OSError:
        return None
    expected = "%s\n%s\n%s\n" % (source, stat.st_mtime_ns, stat.st_size)
    if value == expected and os.path.isfile(image):
        return image
    return None


def prepare():
    source = current_wallpaper()
    if not source:
        return 1
    image, stamp = cache_paths()
    try:
        stat = os.stat(source)
    except OSError:
        return 1
    value = "%s\n%s\n%s\n" % (source, stat.st_mtime_ns, stat.st_size)
    try:
        with open(stamp, encoding="utf-8") as handle:
            if handle.read() == value and os.path.isfile(image):
                print(image)
                return 0
    except OSError:
        pass

    try:
        import cairo
        import gi
        gi.require_version("GdkPixbuf", "2.0")
        from gi.repository import Gdk, GdkPixbuf
    except (ImportError, ValueError) as exc:
        print("kaadzos-lock-image: cairo or GdkPixbuf is missing: %s" % exc,
              file=sys.stderr)
        return 1

    try:
        pixbuf = GdkPixbuf.Pixbuf.new_from_file(source)
        width, height = pixbuf.get_width(), pixbuf.get_height()
        if width > 1920 or height > 1080:
            ratio = min(1920.0 / width, 1080.0 / height)
            pixbuf = pixbuf.scale_simple(
                max(1, int(width * ratio)), max(1, int(height * ratio)),
                GdkPixbuf.InterpType.BILINEAR)
            width, height = pixbuf.get_width(), pixbuf.get_height()
        surface = cairo.ImageSurface(cairo.FORMAT_RGB24, width, height)
        cr = cairo.Context(surface)
        cr.set_source_rgb(0, 0, 0)
        cr.paint()
        Gdk.cairo_set_source_pixbuf(cr, pixbuf, 0, 0)
        cr.paint_with_alpha(0.42)
    except Exception as exc:
        print("kaadzos-lock-image: could not read %s: %s" % (source, exc),
              file=sys.stderr)
        return 1

    os.makedirs(os.path.dirname(image), exist_ok=True)
    temporary = image + ".tmp.%d" % os.getpid()
    temporary_stamp = stamp + ".tmp.%d" % os.getpid()
    try:
        surface.write_to_png(temporary)
        with open(temporary_stamp, "w", encoding="utf-8") as handle:
            handle.write(value)
        os.replace(temporary, image)
        os.replace(temporary_stamp, stamp)
    finally:
        for path in (temporary, temporary_stamp):
            try:
                os.unlink(path)
            except OSError:
                pass
    print(image)
    return 0


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prepare", action="store_true",
                        help="write the dimmed cache and print its path")
    parser.add_argument("--print", dest="show", action="store_true",
                        help="print the current wallpaper only")
    parser.add_argument("--check", action="store_true",
                        help="print the cache only when it is still fresh")
    args = parser.parse_args(argv)
    if args.check:
        image = cache_is_fresh()
        if image:
            print(image)
            return 0
        return 1
    if args.show:
        source = current_wallpaper()
        if not source:
            return 1
        print(source)
        return 0
    if args.prepare:
        return prepare()
    return prepare()


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
