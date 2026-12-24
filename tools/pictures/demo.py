#!/usr/bin/env python3
"""Makes the user folder of a made-up person for pictures of Shinku: tools/pictures/demo.py FOLDER

FOLDER must be new and on a Windows disk. The files get their size without being written, so this is
quick, but they do take the space (about 130 GB) until you delete the folder.
"""
import os, subprocess, sys, time

GB, MB = 10**9, 10**6
CHROME = "AppData/Local/Google/Chrome/User Data"
# folder, size, days since the last change, and how many files share the size
FOLDERS = [
    ("Projects/ember-engine/target", 14.2 * GB, 1, 14), ("Projects/ember-engine/assets", 4.1 * GB, 12, 9),
    ("Projects/atlas-web/node_modules", 1.9 * GB, 3, 12), ("Projects/atlas-web/.next", 1.4 * GB, 3, 5), ("Projects/atlas-web/public", 0.6 * GB, 20, 4),
    ("Projects/pocket-app/node_modules", 2.2 * GB, 210, 10), ("Projects/pocket-app/recordings", 1.7 * GB, 220, 3),
    ("Projects/notebooks/.venv", 3.9 * GB, 130, 8), ("Projects/notebooks/data", 6.3 * GB, 125, 4),
    ("Projects/Lanternfall/Intermediate", 9.6 * GB, 34, 11), ("Projects/Lanternfall/Content", 7.8 * GB, 34, 16),
    ("Projects/ledger-api/bin", 0.4 * GB, 60, 3), ("Projects/ledger-api/obj", 0.7 * GB, 60, 3),
    (CHROME + "/OptGuideOnDeviceModel", 4.3 * GB, 40, 1), (CHROME + "/Default/Code Cache", 0.9 * GB, 0, 5),
    (CHROME + "/Default/Cache/Cache_Data", 1.1 * GB, 0, 6), (CHROME + "/Default/IndexedDB", 0.5 * GB, 0, 2),
    ("AppData/Local/Microsoft/Edge/User Data/Default/Cache/Cache_Data", 0.6 * GB, 9, 4),
    ("AppData/Local/Mozilla/Firefox/Profiles/k3x.default/cache2", 1.2 * GB, 2, 4),
    ("AppData/Local/NVIDIA/DXCache", 2.1 * GB, 1, 5), ("AppData/Local/D3DSCache", 1.6 * GB, 4, 4),
    ("AppData/Local/Steam/htmlcache", 0.7 * GB, 2, 3), ("AppData/Local/EpicGamesLauncher/Saved/webcache_4430", 0.4 * GB, 30, 2),
    ("AppData/Local/UnrealEngine/Common/DerivedDataCache", 5.2 * GB, 34, 7),
    ("AppData/Local/JetBrains/IntelliJIdea2026.1/caches", 1.8 * GB, 6, 4), ("AppData/Local/JetBrains/IntelliJIdea2026.1/LocalHistory", 0.2 * GB, 6, 1),
    ("AppData/Local/Packages/SpotifyAB.SpotifyMusic_zpdnekdrzrea0/LocalCache/Spotify/Data", 3.4 * GB, 1, 8),
    ("AppData/Local/notes-updater", 0.3 * GB, 70, 1), ("AppData/Local/CrashDumps", 0.8 * GB, 45, 3),
    ("AppData/Local/Temp/setup-7f21", 1.3 * GB, 90, 2), ("AppData/Local/pip/cache", 0.9 * GB, 130, 4),
    ("AppData/Roaming/Code/CachedExtensionVSIXs", 0.8 * GB, 8, 3), ("AppData/Roaming/Code/User/workspaceStorage", 0.3 * GB, 1, 2),
    ("AppData/Roaming/discord/Cache/Cache_Data", 0.7 * GB, 0, 3), ("AppData/Roaming/Slack/Cache/Cache_Data", 0.5 * GB, 0, 3),
    (".cargo/registry", 1.7 * GB, 1, 6), (".nuget/packages", 1.1 * GB, 60, 5), (".gradle/caches", 1.5 * GB, 160, 5),
    (".cache/huggingface/hub", 7.4 * GB, 64, 4), (".ollama/models", 9.1 * GB, 25, 3),
    ("Pictures/2025 Lisbon", 5.4 * GB, 300, 18), ("Videos/Talks", 6.6 * GB, 180, 4), ("Documents", 1.2 * GB, 5, 8), ("Downloads", 3.3 * GB, 7, 6),
]
# What tells Shinku that a folder can be built again.
MARKERS = ["ember-engine/Cargo.toml", "atlas-web/package.json", "pocket-app/package.json", "notebooks/.venv/pyvenv.cfg", "Lanternfall/Lanternfall.uproject", "ledger-api/Ledger.csproj"]


NAMES = {
    "Videos": ("keynote.mp4", "workshop.mp4", "interview.mov", "demo.mp4"), "Pictures": ("IMG_{:04}.raw",), "Downloads": ("dataset.zip", "ubuntu.iso", "fonts.zip", "slides.key", "map.pdf", "song.flac"),
    "data": ("images.tar", "labels.parquet", "audio.tar", "text.jsonl"), "assets": ("terrain.pak", "music.pak", "textures.pak", "voices.pak"), "Content": ("Level{:02}.umap",), "recordings": ("session{}.mov",),
}


def file_name(folder, i):
    for part in folder.split("/"):
        if part in NAMES:
            names = NAMES[part]
            return names[i].format(i) if i < len(names) and "{" not in names[i] else f"{i:02}-" + names[0].format(i * 37 + 1)
    return f"{i:02}.bin"


def main():
    root = os.path.abspath(sys.argv[1])
    os.makedirs(root)
    wide = subprocess.run(["wslpath", "-w", root], capture_output=True, text=True, check=True).stdout.strip()
    lines = ["@echo off"]
    for folder, size, _, count in FOLDERS:
        os.makedirs(f"{root}/{folder}")
        # No two files have the same size, like in real folders.
        shares = [1 / (i + 1.5) for i in range(count)]
        for i, share in enumerate(shares):
            path = f"{wide}\\{folder}\\{file_name(folder, i)}".replace("/", "\\")
            lines.append(f'fsutil file createnew "{path}" {int(size * share / sum(shares))} >nul || exit /b 1')
    batch = f"{root}/make.cmd"
    with open(batch, "w", newline="\r\n") as f:
        f.write("\n".join(lines) + "\n")
    subprocess.run(["cmd.exe", "/c", wide + "\\make.cmd"], cwd="/mnt/c", check=True)
    os.remove(batch)
    for marker in MARKERS:
        with open(f"{root}/Projects/{marker}", "w") as f:
            f.write("{}\n")
    now = time.time()
    for marker in MARKERS:
        days = next(d for f, _, d, _ in FOLDERS if f.startswith("Projects/" + marker.split("/")[0]))
        os.utime(f"{root}/Projects/{marker}", (now, now - days * 86400))
    for folder, _, days, _ in FOLDERS:
        for name in os.listdir(f"{root}/{folder}"):
            os.utime(f"{root}/{folder}/{name}", (now, now - days * 86400))
        at = f"{root}/{folder}"
        while at != root and len(os.listdir(at)) > 0:
            newest = max(os.stat(f"{at}/{n}").st_mtime for n in os.listdir(at))
            os.utime(at, (newest, newest))
            at = os.path.dirname(at)


main()
