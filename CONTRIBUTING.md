# Contributing to Shinku

## Add an app

Most of what Shinku knows is one table in [`known.blood`](src/rules/known.blood). A line has the end of the folder's path, its category, the app and, if needed, a note:

```
steam/appcache/librarycache | game | Steam | Steam downloads the pictures of your library again
```

Only add what the app makes or downloads again by itself, never profiles, saved games, messages or login data. Say in the pull request how you know that. `tests/known_tests.blood` checks the table; add your folder to the list there.

## Build

You need [Blood](https://github.com/anomalyco/blood#get-started) 0.0.22 on every system.

### Windows

Build the Windows app from WSL, with:

- Clang and LLD: `sudo apt install clang lld`
- [Visual Studio Build Tools](https://visualstudio.microsoft.com/downloads/#build-tools-for-visual-studio-2022) on Windows, with **Desktop development with C++**

```sh
git clone https://github.com/denizguzel/shinku.git
cd shinku
tools/build/windows.sh        # writes dist/Shinku.exe
```

The script finds the Visual C++ tools and the Windows SDK under `/mnt/c`. Set `VCTOOLS` or `WINSDK` if yours are somewhere else. It also needs `python3`, which adds the icon and version to the exe. `tools/pictures/icon.py` draws `assets/shinku.ico`. A local build gets an icon with a DEV tag, so you can tell it from an installed Shinku, and says DEV in its header; set `SHINKU_RELEASE=1` for the normal one.

`tools/test/windows.sh` tests the exe: its scans, and its window on a hidden desktop, so nothing appears on your screen and your mouse stays yours. It writes screenshots to `dist/shots`. `tools/pictures/shot.sh OUT.png FOLDER` takes a picture of the window the same way, after clicks that you give it. `tools/test/hidden-window.ps1` has the functions for new window tests. `tools/pictures/demo.py` makes the sample folder that the pictures in the README show.

### Linux

The app needs Clang 19 or newer and the headers of the desktop libraries. The script prints the compiler to use, and gets wgpu-native for it:

```sh
sudo apt install clang lld libwayland-dev libxkbcommon-dev libxcb1-dev libxcb-randr0-dev libxcb-render0-dev libfreetype-dev libharfbuzz-dev libfontconfig-dev
BLOOD_CC=$(tools/build/headless-cc.sh desktop) blood build shinku.main --release -o shinku
```

Without `desktop`, the build needs only Clang and can scan with `--time` and `--json`.

### macOS

With Xcode 16 or newer on Apple silicon:

```sh
blood build shinku.main --release -o shinku
```

## Develop

```sh
export BLOOD_CC=$(tools/build/headless-cc.sh)   # only if Wayland or X11 headers are installed
blood test
blood check
blood lint
```

`tools/test/scans.ps1` tests a built `Shinku.exe`: scans, categories, an offscreen frame and the window. Run it from a Windows folder outside `AppData`. `tools/test/unix.sh` does the same for a build on Linux or macOS. `tools/test/update.sh` and `tools/test/update.ps1` let a package update itself to a made-up release. `tools/test/removal.ps1` tests the Recycle Bin and deleting for good with real folders, so it runs only in CI, like `tools/test/removal.sh` for folders in WSL. On every push, CI builds the packages for all three systems and runs these tests on them.

## Where things are

The app is in `src/`, starting with `main.blood`:

| Folder | What belongs there |
|---|---|
| `src/scan` | Reading folders in parallel on each system, and in WSL distributions |
| `src/disk` | The folder tree: building it, filters, names and paths |
| `src/rules` | What can go: the table of known folders, project markers, categories and app names |
| `src/map` | The layout of the map, the waves in its cells and the 3D view |
| `src/app` | What the window shows and how it reacts. No drawing and no disk access |
| `src/view` | Drawing the header, map, panel, lists and 3D view |
| `src/shaders` | The liquid effects. They need Metal, so Windows shows flat tiles |
| `src/window` | Opening the window, its loop and the title bar on Windows |
| `src/system` | Work for the app outside the window: paths, volumes, removing folders and the file manager |
| `src/git` | Git worktree checks |
| `src/update` | The version, and updates from the GitHub releases |
| `src/report` | Output without a window: `--time`, `--json`, `--rest` and `--render` |
| `tests` | The tests that `blood test` runs, by topic |
| `tools/build` | The Windows build, the WSL scanner and the compiler for Linux builds |
| `tools/test` | Tests for built apps and packages |
| `tools/pictures` | Icons, screenshots and the sample folder |
| `tools/release` | The version and the start of a release |
| `packaging` | The installer and the packages |

One file does one job. Keep it under about 250 lines and split it when it takes on a second job; only data such as the table and the shaders can be longer. Do not make catch-all files such as `utils.blood`: put a new file in the folder of its topic, and name it after what it does.

## Removing folders

Only `remove_folder` in `src/system/remove.blood` removes something of the user's. It asks `src/rules/guard.blood` first, and on Windows `src/system/protect.c` checks once more. When in doubt they say no. `tests/guard_tests.blood` lists the places that must stay: add to those lists freely, and never take a line out to make a change pass.

## Release

```sh
tools/release/release.sh 0.2.0
```

This sets the version in `src/update/version.blood`, commits it, tags it and pushes. CI then builds and tests the packages again and publishes them with the commits since the last release. macOS has its own workflow (`macos.yml`), because its runners are often short: the disk image joins the release when it is ready, and `macos-retry.yml` reruns a job that no runner took. The scripts and the installer are in `packaging/`.
