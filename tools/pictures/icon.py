#!/usr/bin/env python3
"""Draws the icons in assets: a drop of blood around the hub of a disk, with the quarter that can go
in coral. The shape is that of `drop_edge` in src/view/tiles.blood and of the shader. Run after
changing it.

shinku.ico is for Windows, shinku.png for Linux and shinku.icns for macOS, which puts it on a tile.
shinku-dev.ico is for local Windows builds: a smaller drop above a yellow DEV tag."""
import math
import struct
import zlib
from pathlib import Path

SIZES = (16, 20, 24, 32, 40, 48, 64, 256)
# The types of PNG images in an .icns file, by their size in pixels.
ICNS = ((b"ic11", 32), (b"ic12", 64), (b"ic07", 128), (b"ic08", 256), (b"ic09", 512), (b"ic10", 1024))

HEIGHT = 1.145
JOIN, BELLY_Y, BELLY_R = 0.4217, 0.715, 0.43
HUB, QUARTER, GAP = 0.11, 0.31, 0.025


def rgb(value):
    return (value >> 16 & 255, value >> 8 & 255, value & 255)


def blend(a, b, t):
    t = min(max(t, 0.0), 1.0)
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def drop(x, y, shine):
    """The colour of the mark at a point in units of its width, or None outside it."""
    if not 0.0 <= y <= HEIGHT:
        return None
    if y >= JOIN:
        half, middle = math.sqrt(max(BELLY_R ** 2 - (y - BELLY_Y) ** 2, 0.0)), 0.5
    else:
        t = y / JOIN
        half, middle = 0.3145 * t ** 1.25, 0.5 + 0.07 * (1.0 - t) ** 2
    if abs(x - middle) > half:
        return None
    dx, dy = x - 0.5, y - BELLY_Y
    r = math.hypot(dx, dy)
    if r < HUB:
        return rgb(0x14070a)
    if dx > GAP and dy > GAP and r < QUARTER:
        return blend(rgb(0xff8f7c), rgb(0xff6456), (dx + dy) / 0.45)
    if dx > -GAP and dy > -GAP and r < QUARTER + GAP:
        return rgb(0x2a040b)
    if shine and dx < -0.12 and dy < 0.12 and abs(math.hypot(dx - 0.03, dy - 0.02) - 0.32) < 0.018:
        return rgb(0xffb4a8)
    return blend(rgb(0xee1f38), rgb(0x7c0619), (x + y - 0.6) / 1.2)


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


def placed(left, top, height, x, y, shine):
    """The mark, `height` pixels high, with the top left of its box at (left, top)."""
    unit = height / HEIGHT
    return drop((x - left) / unit, (y - top) / unit, shine)


def mark(size):
    height = size * 0.98
    left = (size - height / HEIGHT) / 2
    return raster(size, lambda x, y: placed(left, size * 0.01, height, x, y, size >= 32), 4 if size <= 256 else 3)


def in_rounded(x, y, left, top, right, bottom, radius):
    dx = max(left + radius - x, x - (right - radius), 0.0)
    dy = max(top + radius - y, y - (bottom - radius), 0.0)
    return left <= x <= right and top <= y <= bottom and dx * dx + dy * dy <= radius * radius


def tile(size):
    """The macOS icon: the mark on a dark rounded square, with the usual margin around it."""
    edge = size * 100 / 1024
    height = size * 0.60
    left = (size - height / HEIGHT) / 2
    top = (size - height) / 2

    def colour(x, y):
        if not in_rounded(x, y, edge, edge, size - edge, size - edge, size * 185 / 1024):
            return None
        found = placed(left, top, height, x, y, size >= 64)
        return found if found else blend(rgb(0x2a1118), rgb(0x0b0809), (y - edge) / (size - 2 * edge))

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
    height = top + size * 0.04
    left = (size - height / HEIGHT) / 2
    small = size < 48
    # A pixel of the small letters, and the corner of the word.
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
        return placed(left, 0.0, height, x, y, size >= 32)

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
