#!/usr/bin/env python3
"""Read, rescale and write PNG images with the standard library only.

The KaadzOS K mark is a 1536x1024 RGBA PNG, and the artwork generator and the
website need it at other sizes. The build machines have no Pillow, ImageMagick
or Inkscape, so this module decodes the 8-bit non-interlaced PNGs the repo
ships, keeps the alpha coverage of the white mark, and writes plain RGBA PNGs.
"""

import struct
import zlib


def read_png(path):
    """Return (width, height, channels, pixels) for an 8-bit PNG."""
    with open(path, "rb") as handle:
        data = handle.read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("%s is not a PNG" % path)
    pos = 8
    width = height = depth = color = interlace = None
    idat = bytearray()
    while pos + 8 <= len(data):
        (length,) = struct.unpack(">I", data[pos:pos + 4])
        tag = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + length]
        pos += 12 + length
        if tag == b"IHDR":
            (width, height, depth, color, _comp, _filt,
             interlace) = struct.unpack(">IIBBBBB", body)
        elif tag == b"IDAT":
            idat += body
        elif tag == b"IEND":
            break
    if depth != 8 or color not in (2, 6) or interlace != 0:
        raise ValueError("%s is not an 8-bit non-interlaced RGB(A) PNG" % path)
    channels = 4 if color == 6 else 3
    stride = width * channels
    raw = zlib.decompress(bytes(idat))
    out = bytearray(width * height * channels)
    previous = bytearray(stride)
    pos = 0
    for y in range(height):
        kind = raw[pos]
        pos += 1
        line = bytearray(raw[pos:pos + stride])
        pos += stride
        if kind == 1:
            for i in range(channels, stride):
                line[i] = (line[i] + line[i - channels]) & 0xff
        elif kind == 2:
            for i in range(stride):
                line[i] = (line[i] + previous[i]) & 0xff
        elif kind == 3:
            for i in range(stride):
                left = line[i - channels] if i >= channels else 0
                line[i] = (line[i] + ((left + previous[i]) >> 1)) & 0xff
        elif kind == 4:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                b = previous[i]
                c = previous[i - channels] if i >= channels else 0
                pa = abs(b - c)
                pb = abs(a - c)
                pc = abs(a + b - 2 * c)
                if pa <= pb and pa <= pc:
                    predictor = a
                elif pb <= pc:
                    predictor = b
                else:
                    predictor = c
                line[i] = (line[i] + predictor) & 0xff
        elif kind != 0:
            raise ValueError("%s uses PNG filter %d" % (path, kind))
        out[y * stride:(y + 1) * stride] = line
        previous = line
    return width, height, channels, out


def resize_channel(width, height, pixels, new_w, new_h, channels=1):
    """Box-filter one channel (or interleaved group) to a new size."""
    out = bytearray(new_w * new_h * channels)
    x_scale = width / float(new_w)
    y_scale = height / float(new_h)
    for y in range(new_h):
        y0 = min(height - 1, int(y * y_scale))
        y1 = max(y0 + 1, min(height, int((y + 1) * y_scale)))
        for x in range(new_w):
            x0 = min(width - 1, int(x * x_scale))
            x1 = max(x0 + 1, min(width, int((x + 1) * x_scale)))
            total = [0] * channels
            count = 0
            for sy in range(y0, y1):
                base = (sy * width + x0) * channels
                for sx in range(x1 - x0):
                    index = base + sx * channels
                    for channel in range(channels):
                        total[channel] += pixels[index + channel]
                count += x1 - x0
            offset = (y * new_w + x) * channels
            for channel in range(channels):
                out[offset + channel] = total[channel] // count
    return out


def write_rgba_png(path, width, height, pixels):
    """Write an RGBA PNG from a raw 4-channel buffer."""
    stride = width * 4
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        raw += pixels[y * stride:(y + 1) * stride]

    def chunk(tag, data):
        body = tag + data
        return (struct.pack(">I", len(data)) + body
                + struct.pack(">I", zlib.crc32(body) & 0xffffffff))

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as handle:
        handle.write(png)


def mark_coverage(path):
    """Return (width, height, alpha) for the white mark, one byte per pixel."""
    width, height, channels, pixels = read_png(path)
    if channels == 4:
        alpha = bytearray(width * height)
        for index in range(width * height):
            alpha[index] = pixels[index * 4 + 3]
        return width, height, alpha
    return width, height, bytearray(b"\xff" * (width * height))


def scaled_mark(path, box_w, box_h):
    """Return (width, height, alpha, offset) for the mark fitted in a box.

    The mark keeps its aspect ratio inside the box and is centred, so a square
    icon slot shows the whole mark with equal empty margins.
    """
    width, height, alpha = mark_coverage(path)
    scale = min(box_w / float(width), box_h / float(height))
    new_w = max(1, int(round(width * scale)))
    new_h = max(1, int(round(height * scale)))
    return new_w, new_h, resize_channel(width, height, alpha, new_w, new_h)
