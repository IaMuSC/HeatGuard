#!/usr/bin/env python3
"""Generate HeatGuard's app icon (.iconset + .icns) with the standard library.

The artwork is drawn in Python (no Pillow, no Xcode asset catalog). The PNGs are
written to ``Resources/AppIcon.iconset`` using the names ``iconutil`` expects,
and the ICNS is then built with ``iconutil`` when it is available.

Why the change: the old writer labelled its PNG payloads ``icp4``/``icp5``/
``icp6``. Those are legacy types (``icp6`` is the 48x48 slot, not 64x64) and the
file had no Retina entries at all (``ic11``–``ic14``). NSImage is lenient and
still drew something, but Icon Services -- the service Finder and Launchpad use
-- could not build an icon family from it, so the app showed a blank/generic
icon even after ``lsregister``. A normal ``iconutil``-built ICNS carries
``ic04``, ``ic05``, ``ic06``, ``ic07``–``ic10`` and the ``@2x`` entries
``ic11``–``ic14``.

Requires only Command Line Tools. Without ``iconutil`` a pure-Python ICNS writer
emits the same chunk types, so the script still works on other hosts.
"""

import math
import os
import struct
import subprocess
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONSET = os.path.join(ROOT, "Resources", "AppIcon.iconset")
OUTPUT = os.path.join(ROOT, "Resources", "AppIcon.icns")

# The master is drawn at 2048x2048 and area-averaged down. Successive 2x box
# downsamples are exactly equivalent to averaging the full block, so the small
# sizes keep clean edges without re-running the drawing code.
WORK_SIZE = 2048

# iconutil iconset filename -> ICNS chunk type, with the PNG pixel size.
ICNS_TYPES = [
    ("icon_16x16.png", "ic04", 16),
    ("icon_16x16@2x.png", "ic11", 32),
    ("icon_32x32.png", "ic05", 32),
    ("icon_32x32@2x.png", "ic12", 64),
    ("icon_64x64.png", "ic06", 64),
    ("icon_128x128.png", "ic07", 128),
    ("icon_128x128@2x.png", "ic13", 256),
    ("icon_256x256.png", "ic08", 256),
    ("icon_256x256@2x.png", "ic14", 512),
    ("icon_512x512.png", "ic09", 512),
    ("icon_512x512@2x.png", "ic10", 1024),
]


def rgba(hex_color):
    value = hex_color.lstrip("#")
    return tuple(int(value[index:index + 2], 16) for index in (0, 2, 4)) + (255,)


def blend(a, b, amount):
    return tuple(round(a[i] * (1 - amount) + b[i] * amount) for i in range(4))


def set_pixel(pixels, size, x, y, color):
    if 0 <= x < size and 0 <= y < size:
        index = (y * size + x) * 4
        pixels[index:index + 4] = bytes(color)


def rounded_rect(pixels, size, box, radius, color):
    left, top, right, bottom = box
    radius_squared = radius * radius
    for y in range(max(0, top), min(size, bottom)):
        for x in range(max(0, left), min(size, right)):
            cx = min(max(x, left + radius), right - radius - 1)
            cy = min(max(y, top + radius), bottom - radius - 1)
            if (x - cx) ** 2 + (y - cy) ** 2 <= radius_squared:
                set_pixel(pixels, size, x, y, color)


def polygon(pixels, size, points, color):
    low = max(0, min(point[1] for point in points))
    high = min(size - 1, max(point[1] for point in points))
    for y in range(low, high + 1):
        scan = y + 0.5
        crossings = []
        for index, (x1, y1) in enumerate(points):
            x2, y2 = points[(index + 1) % len(points)]
            if (y1 <= scan < y2) or (y2 <= scan < y1):
                crossings.append(x1 + (scan - y1) * (x2 - x1) / (y2 - y1))
        crossings.sort()
        for index in range(0, len(crossings) - 1, 2):
            for x in range(max(0, math.ceil(crossings[index])), min(size, math.ceil(crossings[index + 1]))):
                set_pixel(pixels, size, x, y, color)


def stroke_line(pixels, size, start, end, width, color):
    x1, y1 = start
    x2, y2 = end
    radius = width / 2
    low_x = max(0, int(min(x1, x2) - radius - 1))
    high_x = min(size, int(max(x1, x2) + radius + 2))
    low_y = max(0, int(min(y1, y2) - radius - 1))
    high_y = min(size, int(max(y1, y2) + radius + 2))
    dx, dy = x2 - x1, y2 - y1
    length_squared = dx * dx + dy * dy
    for y in range(low_y, high_y):
        for x in range(low_x, high_x):
            if length_squared == 0:
                t = 0
            else:
                t = max(0, min(1, ((x + 0.5 - x1) * dx + (y + 0.5 - y1) * dy) / length_squared))
            px, py = x1 + t * dx, y1 + t * dy
            if (x + 0.5 - px) ** 2 + (y + 0.5 - py) ** 2 <= radius * radius:
                set_pixel(pixels, size, x, y, color)


def line_path(pixels, size, points, width, color):
    for start, end in zip(points, points[1:]):
        stroke_line(pixels, size, start, end, width, color)


def png_chunk(kind, content):
    payload = kind + content
    return struct.pack(">I", len(content)) + payload + struct.pack(">I", zlib.crc32(payload) & 0xFFFFFFFF)


def encode_png(size, pixels):
    rows = bytearray()
    for y in range(size):
        rows.append(0)
        start = y * size * 4
        rows.extend(pixels[start:start + size * 4])
    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", header) + png_chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + png_chunk(b"IEND", b"")


def gradient_background(pixels, size):
    """Full-bleed rounded square with a vertical navy-to-teal gradient.

    The colour only depends on the row, so each row is written with one slice
    assignment instead of one call per pixel.
    """
    navy = rgba("#10243B")
    teal = rgba("#14536A")
    radius = 220 * size / 1024
    radius_squared = radius * radius
    for y in range(size):
        color = bytes(blend(navy, teal, (y / max(1, size - 1)) * 0.72))
        cy = min(max(y + 0.5, radius), size - radius)
        vertical = (y + 0.5 - cy) ** 2
        span = size
        if vertical > 0:
            # Inside a rounded corner the row is narrower than the full square.
            span = 2 * (size / 2 - (radius - math.sqrt(max(0.0, radius_squared - vertical))))
        left_edge = (size - span) / 2
        right_edge = left_edge + span
        # Pixel x is inside when its centre x+0.5 lies within the row's span.
        left = int(max(0, math.ceil(left_edge - 0.5)))
        right = int(min(size, math.floor(right_edge - 0.5) + 1))
        if right <= left:
            continue
        start = (y * size + left) * 4
        pixels[start:start + (right - left) * 4] = color * (right - left)


def render_master():
    size = WORK_SIZE
    scale = size / 1024
    pixels = bytearray(size * size * 4)
    gradient_background(pixels, size)

    def scaled(value):
        return int(round(value * scale))

    # Heat waves above a closed laptop.
    wave_colors = [rgba("#FFB44A"), rgba("#FFD36C"), rgba("#FF8B56")]
    for index, center in enumerate((382, 512, 642)):
        points = []
        for step in range(33):
            y = 225 + step * 4.4
            x = center + math.sin(step / 4.3 + index * 0.25) * 21
            points.append((scaled(x), scaled(y)))
        line_path(pixels, size, points, scaled(27), wave_colors[index])

    # Lid, seam, and tapered base.
    rounded_rect(pixels, size, (scaled(255), scaled(403), scaled(769), scaled(553)), scaled(36), rgba("#DDE9F2"))
    rounded_rect(pixels, size, (scaled(268), scaled(526), scaled(756), scaled(548)), scaled(8), rgba("#71889C"))
    polygon(pixels, size,
            [(scaled(257), scaled(558)), (scaled(767), scaled(558)), (scaled(836), scaled(681)), (scaled(188), scaled(681))],
            rgba("#B7CAD8"))
    polygon(pixels, size,
            [(scaled(219), scaled(660)), (scaled(805), scaled(660)), (scaled(836), scaled(681)), (scaled(188), scaled(681))],
            rgba("#89A5B8"))
    rounded_rect(pixels, size, (scaled(482), scaled(638), scaled(542), scaled(650)), scaled(6), rgba("#4E718A"))

    # A small teal status light marks the awake state.
    rounded_rect(pixels, size, (scaled(492), scaled(572), scaled(532), scaled(612)), scaled(20), rgba("#55E2C2"))
    return size, pixels


def downsample(pixels, size):
    """Area-average 2x2 blocks. Exact and cheap; returns (size // 2, bytes)."""
    half = size // 2
    out = bytearray(half * half * 4)
    stride = size * 4
    for y in range(half):
        row_a = (2 * y) * stride
        row_b = row_a + stride
        target = y * half * 4
        for x in range(half):
            src = 4 * x * 2
            for channel in range(4):
                value = (pixels[row_a + src + channel]
                         + pixels[row_a + src + 4 + channel]
                         + pixels[row_b + src + channel]
                         + pixels[row_b + src + 4 + channel])
                out[target + x * 4 + channel] = value // 4
    return half, out


def write_icns_python(path, images):
    """Fallback ICNS writer using the standard PNG chunk types only."""
    chunks = []
    for _name, kind, pixels in ICNS_TYPES:
        image = images[pixels]
        chunks.append(kind.encode("ascii") + struct.pack(">I", len(image) + 8) + image)
    payload = b"".join(chunks)
    with open(path, "wb") as icon:
        icon.write(b"icns" + struct.pack(">I", len(payload) + 8) + payload)


def main():
    os.makedirs(ICONSET, exist_ok=True)
    size, pixels = render_master()
    images = {}
    # 1024 is the largest iconset member; walk down to 16.
    sizes = {}
    current_size, current = size, pixels
    while current_size >= 16:
        if current_size <= 1024:
            sizes[current_size] = current
        current_size, current = downsample(current, current_size)
    for name, _kind, pixel_size in ICNS_TYPES:
        if pixel_size not in sizes:
            continue
        png = encode_png(pixel_size, sizes[pixel_size])
        images[pixel_size] = png
        if name == "icon_64x64.png":
            # iconutil has no 64x64 iconset slot; ic06 comes from the fallback only.
            continue
        with open(os.path.join(ICONSET, name), "wb") as handle:
            handle.write(png)

    used_iconutil = False
    try:
        subprocess.run(["iconutil", "-c", "icns", ICONSET, "-o", OUTPUT],
                       check=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        used_iconutil = True
    except (OSError, subprocess.CalledProcessError):
        write_icns_python(OUTPUT, images)
    print("iconset: %s" % ICONSET)
    print("icns: %s (%s)" % (OUTPUT, "iconutil" if used_iconutil else "built-in writer"))


if __name__ == "__main__":
    main()
