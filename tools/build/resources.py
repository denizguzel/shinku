#!/usr/bin/env python3
"""Adds the icon, Shinku's version info and the scanner for WSL to Blood's blood0.res, before either Windows link.

Usage: resources.py path/to/blood0.res. Blood's manifest is kept, its "blood0" version info is replaced.
The scanner is the file `scanner` next to blood0.res, from tools/build/scanner.sh.
Without SHINKU_RELEASE in the environment the exe gets the DEV icon, the name "Shinku (dev)" and a mark that puts
DEV in the header.
"""
import os
import re
import struct
import sys
from pathlib import Path

ICON, RCDATA, GROUP_ICON, VERSION = 3, 10, 14, 16
ROOT = Path(__file__).resolve().parents[2]


def pad(data):
    return data + bytes(-len(data) % 4)


def entries(res):
    """Each resource of a .res file as (type, bytes). Blood and this script use numbered types."""
    at = 0
    while at < len(res):
        size, header = struct.unpack_from("<II", res, at)
        end = at + (header + size + 3) // 4 * 4
        yield struct.unpack_from("<H", res, at + 10)[0], res[at:end]
        at = end


def resource(kind, name, data):
    header = struct.pack("<IIHHHHIHHII", len(data), 32, 0xFFFF, kind, 0xFFFF, name, 0, 0x30, 0x409, 0, 0)
    return header + pad(data)


def icons(ico):
    """One ICON per image, and the GROUP_ICON that Explorer and LoadImage look up as number 1."""
    count = struct.unpack_from("<H", ico, 4)[0]
    out, group = b"", struct.pack("<HHH", 0, 1, count)
    for i in range(count):
        entry = ico[6 + 16 * i : 22 + 16 * i]
        size, offset = struct.unpack_from("<II", entry, 8)
        out += resource(ICON, i + 1, ico[offset : offset + size])
        group += entry[:12] + struct.pack("<H", i + 1)
    return out + resource(GROUP_ICON, 1, group)


def wide(text):
    return (text + "\0").encode("utf-16-le")


def node(key, value=b"", children=(), text=False):
    """One block of VS_VERSIONINFO. Text values are counted in characters, others in bytes."""
    body = pad(bytes(6) + wide(key)) + value
    for child in children:
        body = pad(body) + child
    length = len(value) // 2 if text else len(value)
    return struct.pack("<HHH", len(body), length, int(text or not value)) + body[6:]


def version_info(version, description):
    major, minor, patch = (int(part) for part in version.split("."))
    high, low = major << 16 | minor, patch << 16
    fixed = struct.pack("<13I", 0xFEEF04BD, 0x10000, high, low, high, low, 0x3F, 0, 0x40004, 1, 0, 0, 0)
    strings = {
        "FileDescription": description,
        "FileVersion": version,
        "InternalName": "Shinku",
        "OriginalFilename": "Shinku.exe",
        "ProductName": "Shinku",
        "ProductVersion": version,
    }
    table = node("040904B0", children=[node(k, wide(v), text=True) for k, v in strings.items()])
    translation = node("Translation", struct.pack("<HH", 0x409, 1200))
    blocks = [node("StringFileInfo", children=[table]), node("VarFileInfo", children=[translation])]
    return resource(VERSION, 1, node("VS_VERSION_INFO", fixed, blocks))


def main():
    path = Path(sys.argv[1])
    version = re.search(r'^pub const VERSION: str = "([^"]+)"', ROOT.joinpath("src/update/version.blood").read_text(encoding="utf-8"), re.M)[1]
    kept = b"".join(raw for kind, raw in entries(path.read_bytes()) if kind not in (ICON, RCDATA, GROUP_ICON, VERSION))
    release = os.environ.get("SHINKU_RELEASE")
    icon, description = ("shinku.ico", "Shinku") if release else ("shinku-dev.ico", "Shinku (dev)")
    dev = b"" if release else resource(RCDATA, 2, b"dev")
    path.write_bytes(kept + icons(ROOT.joinpath("assets", icon).read_bytes()) + version_info(version, description)
        + resource(RCDATA, 1, path.with_name("scanner").read_bytes()) + dev)


if __name__ == "__main__":
    main()
