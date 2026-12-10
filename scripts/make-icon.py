#!/usr/bin/env python3
"""Generate HeatGuard's app icon and ICNS file using only the Python standard library."""

import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUTPUT = os.path.join(ROOT, "Resources", "AppIcon.icns")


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


def make_icon(size):
    scale = size / 1024 * 2
    work_size = size * 2
    pixels = bytearray(work_size * work_size * 4)
    navy = rgba("#10243B")
    teal = rgba("#14536A")
    corner = 220 * scale
    for y in range(work_size):
        amount = y / max(1, work_size - 1)
        color = blend(navy, teal, amount * 0.72)
        for x in range(work_size):
            radius = corner
            cx = min(max(x + 0.5, radius), work_size - radius)
            cy = min(max(y + 0.5, radius), work_size - radius)
            if (x + 0.5 - cx) ** 2 + (y + 0.5 - cy) ** 2 <= radius * radius:
                set_pixel(pixels, work_size, x, y, color)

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
        line_path(pixels, work_size, points, scaled(27), wave_colors[index])

    # Lid, seam, and tapered base.
    rounded_rect(pixels, work_size, (scaled(255), scaled(403), scaled(769), scaled(553)), scaled(36), rgba("#DDE9F2"))
    rounded_rect(pixels, work_size, (scaled(268), scaled(526), scaled(756), scaled(548)), scaled(8), rgba("#71889C"))
    polygon(pixels, work_size,
            [(scaled(257), scaled(558)), (scaled(767), scaled(558)), (scaled(836), scaled(681)), (scaled(188), scaled(681))],
            rgba("#B7CAD8"))
    polygon(pixels, work_size,
            [(scaled(219), scaled(660)), (scaled(805), scaled(660)), (scaled(836), scaled(681)), (scaled(188), scaled(681))],
            rgba("#89A5B8"))
    rounded_rect(pixels, work_size, (scaled(482), scaled(638), scaled(542), scaled(650)), scaled(6), rgba("#4E718A"))

    # A small teal status light marks the awake state.
    rounded_rect(pixels, work_size, (scaled(492), scaled(572), scaled(532), scaled(612)), scaled(20), rgba("#55E2C2"))

    downsampled = bytearray(size * size * 4)
    for y in range(size):
        for x in range(size):
            source_indices = [((2 * y + dy) * work_size + 2 * x + dx) * 4 for dy in (0, 1) for dx in (0, 1)]
            target = (y * size + x) * 4
            for channel in range(4):
                downsampled[target + channel] = sum(pixels[index + channel] for index in source_indices) // 4
    return encode_png(size, downsampled)


def main():
    os.makedirs(os.path.dirname(OUTPUT), exist_ok=True)
    chunks = []
    for size, kind in [(16, b"icp4"), (32, b"icp5"), (64, b"icp6"), (128, b"ic07"),
                       (256, b"ic08"), (512, b"ic09"), (1024, b"ic10")]:
        image = make_icon(size)
        chunks.append(kind + struct.pack(">I", len(image) + 8) + image)
    payload = b"".join(chunks)
    with open(OUTPUT, "wb") as icon:
        icon.write(b"icns" + struct.pack(">I", len(payload) + 8) + payload)
    print(OUTPUT)


if __name__ == "__main__":
    main()
