#!/usr/bin/env python3
"""Draws the icons in assets using Shinku's canonical sliced-drop mark (60-degree sliced crimson
teardrop, matching handcut-sh/brand, src/view/tiles.blood, and src/shaders/fill.blood).

shinku.ico is for Windows, shinku.png for Linux and shinku.icns for macOS, which puts it on a tile.
shinku-dev.ico is for local Windows builds: a smaller drop above a yellow DEV tag."""
import math
import struct
import zlib
from pathlib import Path

SIZES = (16, 20, 24, 32, 40, 48, 64, 256)
# The types of PNG images in an .icns file, by their size in pixels.
ICNS = ((b"ic11", 32), (b"ic12", 64), (b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024))

# Exact 64x64 Euclidean geometry of the sliced teardrop:
# Circle centered at (32, 39) radius 17, 60-degree tangent cone meeting at (32, 5),
# sliced by a 4-unit 60-degree kerf along normal (sqrt(3)/2, 1/2).
SQRT3 = math.sqrt(3.0)
COS30 = SQRT3 / 2.0
CUT_LEFT = 45.214
CUT_RIGHT = 49.214
DROP_TOP = 5.0
DROP_BOTTOM = 56.0
DROP_HEIGHT = DROP_BOTTOM - DROP_TOP
DROP_MID_Y = (DROP_TOP + DROP_BOTTOM) / 2.0
# Windows/Linux unboxed app icons fill 96% of the canvas height so the bare drop
# matches neighboring taskbar icons in optical weight.
MARK_FILL = 0.96


def rgb(value):
    return (value >> 16 & 255, value >> 8 & 255, value & 255)


def blend(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def sliced_drop(ux, uy, main_hex=0xe3243d, accent_hex=0xff7a6b):
    """Returns RGB color at (ux, uy) in 64x64 mark coordinates, or None outside the mark."""
    if uy < 5.0 or uy > 56.0:
        return None
    if uy <= 30.5:
        half = (uy - 5.0) / SQRT3
    else:
        dy = uy - 39.0
        half = math.sqrt(max(289.0 - dy * dy, 0.0))
    if abs(ux - 32.0) > half:
        return None
    s = COS30 * ux + 0.5 * uy
    if s <= CUT_LEFT:
        return rgb(main_hex)
    if s >= CUT_RIGHT:
        return rgb(accent_hex)
    return None


def raster(size, colour, fine=4):
    """RGBA rows of a picture that `colour` describes point by point."""
    rows = []
    for py in range(size):
        row = bytearray()
        for px in range(size):
            total, hits = [0.0, 0.0, 0.0], 0
            for j in range(fine):
                for i in range(fine):
                    c = colour(px + (i + 0.5) / fine, py + (j + 0.5) / fine)
                    if c is not None:
                        hits += 1
                        for k in range(3):
                            total[k] += c[k]
            if hits:
                row += bytes(round(v / hits) for v in total)
                row.append(round(255 * hits / fine ** 2))
            else:
                row += bytes(4)
        rows.append(bytes(row))
    return rows


def mark(size):
    scale = DROP_HEIGHT / (size * MARK_FILL)
    half = size / 2.0
    return raster(
        size,
        lambda x, y: sliced_drop(32.0 + (x - half) * scale, DROP_MID_Y + (y - half) * scale),
        4 if size <= 256 else 3,
    )


def in_rounded(x, y, left, top, right, bottom, radius):
    dx = max(left + radius - x, x - (right - radius), 0.0)
    dy = max(top + radius - y, y - (bottom - radius), 0.0)
    return left <= x <= right and top <= y <= bottom and dx * dx + dy * dy <= radius * radius


def tile(size):
    """The macOS icon: the sliced teardrop on a deep crimson rounded square tile."""
    edge = size * 100 / 1024
    inner = size - 2.0 * edge
    # Place the 64x64 mark centered inside the tile at 78% of the tile span.
    span = inner * 0.78
    origin = (size - span) / 2.0
    scale = 64.0 / span

    def colour(x, y):
        if not in_rounded(x, y, edge, edge, size - edge, size - edge, size * 185 / 1024):
            return None
        found = sliced_drop((x - origin) * scale, (y - origin) * scale, main_hex=0xf3f3ef, accent_hex=0xff9d92)
        return found if found else blend(rgb(0xc6152e), rgb(0x9b0d21), (y - edge) / inner)

    return raster(size, colour, 4 if size <= 256 else 2)


# The letters of the tag as strokes in a box of 2 by 4, and as pixels of 3 by 5.
STROKES = {
    "D": (((0, 0), (0, 4)), ((0, 0), (1.2, 0)), ((1.2, 0), (2, 1)), ((2, 1), (2, 3)), ((2, 3), (1.2, 4)), ((1.2, 4), (0, 4))),
    "E": (((0, 0), (0, 4)), ((0, 0), (2, 0)), ((0, 2), (1.6, 2)), ((0, 4), (2, 4))),
    "V": (((0, 0), (1, 4)), ((1, 4), (2, 0))),
}
PIXELS = {"D": ("##.", "#.#", "#.#", "#.#", "##."), "E": ("###", "#..", "##.", "#..", "###"), "V": ("#.#", "#.#", "#.#", "#.#", ".#.")}


def near(x, y, a, b, reach):
    vx, vy = b[0] - a[0], b[1] - a[1]
    t = min(max(((x - a[0]) * vx + (y - a[1]) * vy) / (vx * vx + vy * vy), 0.0), 1.0)
    return math.hypot(x - a[0] - t * vx, y - a[1] - t * vy) <= reach


def dev(size):
    """A smaller mark above a DEV tag. Small sizes get letters that sit on whole pixels."""
    tall = max(7, round(size * 0.40))
    top = size - tall
    span = top * 1.12
    ox = (size - span) / 2.0
    oy = -span * 0.05
    scale = 64.0 / span
    small = size < 48
    dot = max(1, min((size - 2) // 11, (tall - 2) // 5))
    x0, y0 = (size - 11 * dot) // 2, top + (tall - 5 * dot + 1) // 2
    step = tall * 0.15

    def letter(x, y):
        if small:
            column, row = int((x - x0) // dot), int((y - y0) // dot)
            if 0 <= column < 11 and 0 <= row < 5 and column % 4 < 3:
                return PIXELS["DEV"[column // 4]][row][column % 4] == "#"
            return False
        for i, name in enumerate("DEV"):
            u, v = (x - size / 2) / step - (i * 3.4 - 4.4), (y - top - tall / 2) / step + 2
            if any(near(u, v, a, b, 0.42) for a, b in STROKES[name]):
                return True
        return False

    def colour(x, y):
        if in_rounded(x, y, 0, top, size, size, 0 if size < 24 else size * 0.09):
            return rgb(0x0b0809) if letter(x, y) else rgb(0xd9b15c)
        return sliced_drop((x - ox) * scale, (y - oy) * scale)

    return raster(size, colour)


def png(size, rows):
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    data = zlib.compress(b"".join(b"\0" + row for row in rows), 9)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", data) + chunk(b"IEND", b"")


def dib(size, rows):
    """A bitmap as .ico files hold it: bottom up, BGRA, then a mask of the clear pixels."""
    pixels, mask = bytearray(), bytearray()
    for row in reversed(rows):
        for i in range(0, len(row), 4):
            r, g, b, a = row[i:i + 4]
            pixels += bytes((b, g, r, a))
        bits = bytearray((size + 31) // 32 * 4)
        for x in range(size):
            if row[4 * x + 3] == 0:
                bits[x // 8] |= 0x80 >> (x % 8)
        mask += bits
    return struct.pack("<IiiHHIIiiII", 40, size, size * 2, 1, 32, 0, len(pixels) + len(mask), 0, 0, 0, 0) + bytes(pixels + mask)


def ico(draw):
    images = [(s, png(s, draw(s)) if s == 256 else dib(s, draw(s))) for s in SIZES]
    entries, offset = b"", 6 + 16 * len(images)
    for size, data in images:
        entries += struct.pack("<BBBBHHII", size % 256, size % 256, 0, 0, 1, 32, len(data), offset)
        offset += len(data)
    return struct.pack("<HHH", 0, 1, len(images)) + entries + b"".join(data for _, data in images)


def icns():
    body = b""
    for kind, size in ICNS:
        data = png(size, tile(size))
        body += kind + struct.pack(">I", len(data) + 8) + data
    return b"icns" + struct.pack(">I", len(body) + 8) + body


def main():
    assets = Path(__file__).resolve().parents[2] / "assets"
    assets.joinpath("shinku.ico").write_bytes(ico(mark))
    assets.joinpath("shinku-dev.ico").write_bytes(ico(dev))
    assets.joinpath("shinku.png").write_bytes(png(512, mark(512)))
    assets.joinpath("shinku.icns").write_bytes(icns())


if __name__ == "__main__":
    main()
