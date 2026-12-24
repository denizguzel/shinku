<div align="center">

<img src="assets/shinku.png" width="96" alt="">

# Shinku 真紅

**Your disk is full. Shinku shows you what can go.**

A fast, native disk explorer that marks in red what your tools and apps can build or download again.

[![Latest release](https://img.shields.io/github/v/release/denizguzel/shinku?color=b81128&label=release)](https://github.com/denizguzel/shinku/releases/latest)
[![CI](https://img.shields.io/github/actions/workflow/status/denizguzel/shinku/ci.yml?branch=master&label=tests)](https://github.com/denizguzel/shinku/actions/workflows/ci.yml)
[![MIT license](https://img.shields.io/github/license/denizguzel/shinku?color=6b5a58)](LICENSE)

[**Download for Windows, macOS and Linux**](https://github.com/denizguzel/shinku/releases/latest) · [What it finds](#what-it-finds) · [Is it safe?](#is-it-safe) · [Install](#install)

![Shinku showing the user folder of a made-up person: 83.7 of 121.7 GB is red](docs/shinku.png)

</div>

Other disk tools tell you what is **large**. Shinku also tells you what is **replaceable**: the `target` folder of a project you left in spring, three browsers' caches, AI models you tried once, the shader cache of a game you finished. Almost everything red comes back by itself when you need it, and the rest is leftovers: old logs, installers and temporary files.

*Shinku* (真紅) is Japanese for deep crimson. It sounds almost like *shinkū* (真空), vacuum.

## Why Shinku

- **It knows your apps.** More than 300 known folders in 26 categories, from `node_modules` and Rust builds to Chrome, Steam, Spotify, Unreal Engine and NVIDIA drivers.
- **It is fast.** The map draws itself while Shinku reads. On the PC it is developed on, a drive with 2 million files takes 4 to 6 seconds.
- **It looks inside WSL.** Windows sees one huge `ext4.vhdx`. Shinku shows the Linux folders in it.
- **It tells you what happens next.** Each folder says what brings it back: `npm install`, the next build, or a new download.
- **It is careful.** Profiles, saved games, messages and logins are not red. Shinku only looks, until you turn on delete mode.
- **It is really native.** One small app without Electron, written in [Blood](https://github.com/anomalyco/blood) and drawn with Direct3D 12, Metal or Vulkan.

## What it finds

| Category | Examples |
|---|---|
| Builds | Rust target folders under any name, `.next`, `.turbo`, .NET, Gradle, Maven, CMake, Flutter, Swift, Elixir, Zig |
| Dependencies | `node_modules`, Python environments, and the downloads of npm, pnpm, Bun, uv, pip, Cargo, NuGet, Homebrew, apt and others |
| AI models | Hugging Face, Ollama, LM Studio, llama.cpp |
| Browsers | Chrome, Edge, Firefox, Brave, Opera, Vivaldi, Safari, Arc, Zen |
| Editors and IDEs | VS Code and its forks, JetBrains, Visual Studio, Android Studio |
| Game launchers | Steam, Epic Games, Ubisoft Connect, EA app, GOG Galaxy, Minecraft |
| Game engines | Unreal Engine, Unity and Godot data that the engine builds again |
| Shader caches | DirectX, NVIDIA, AMD, Intel, Mesa, Steam |
| Offline media | Songs that Spotify can download again |
| App caches | Discord, Slack, Teams, Telegram, Adobe, DaVinci Resolve, Plex and every other Electron app |
| Unknown caches | Folders in `.cache` that Shinku does not know. Look inside before you delete one |
| Installers and updates | Installers that updaters keep, NVIDIA drivers, Windows Update, `Windows.old` |
| Logs and crash reports | Crash dumps, app logs, the system journal |
| Temporary files | Folders in the temporary folders that nobody changed for a week |
| Trash | The Recycle Bin and the trash of macOS and Linux |
| Git worktrees | Linked worktrees, with local changes and pull request state |

![The Browsers category, grouped by app: Chrome, Firefox and Edge](docs/browsers.png)

Select a category such as **Browsers** or **App caches** to see it grouped by app, and pick an app to show only its folders. You can also search by path, category or app, and filter by size and by how long nobody changed a folder.

**An app is missing?** Add one line to the table in [`known.blood`](src/rules/known.blood), or [open an issue](https://github.com/denizguzel/shinku/issues) with the path of its cache.

## How to use it

1. Start Shinku. It reads your user folder on Windows, and the whole disk elsewhere. Drop another folder or drive on `Shinku.exe` to read that.
2. Look for the big red tiles, or select a category on the right. **Matches only** redraws the map with just those folders.
3. Pick a folder to see what it is, when it last changed and what brings it back.
4. **Show in File Explorer** takes you there. **Open** (Ctrl+O) and **Copy Path** (Ctrl+Shift+C) work too.
5. To remove folders with Shinku, turn on **Delete mode** at the top. Pick a folder or check several, and confirm.

**Worktrees** lists linked Git worktrees, with their local changes and the state of their pull request, so you can find the ones that are done.

## Is it safe?

- **Shinku only looks, until you say otherwise.** Delete mode is off each time it starts, and it explains itself before you turn it on. The whole window turns red while it is on.
- **Folders go to the Recycle Bin or the Trash**, where you can restore them. If a folder does not fit there, Shinku leaves it alone. Folders in WSL have no Recycle Bin, so Shinku removes them only when you chose to delete for good.
- **Deleting for good is a separate choice** with its own warning and a second confirmation for each step. You cannot undo it.
- **System and personal folders stay, always.** Shinku refuses drives and their top folders, Windows, Program Files, `/usr`, `/etc` and the like, your home and the folders right in it, `.ssh`, `.git`, and itself. It checks that when it shows the button and again right before it acts. On Windows it also asks the system where those folders really are.
- **It removes what you saw, or nothing.** If the folder was replaced or moved since the scan, or is reached through a link, Shinku stops. It never follows links, and it leaves folders with online-only files alone.
- **It lists what an app makes or downloads again by itself.** It leaves out profiles, saved games, messages, login data and offline databases, and the local history of JetBrains IDEs. Temporary folders count only when nobody changed them for a week.
- **It says when it is not sure.** Folders in `.cache` that it does not know are in their own category, **Unknown caches**.
- **Your files stay yours.** Shinku has no account and no telemetry. It only asks GitHub for a newer release, and for a pull request when you click that button.

Shinku recognizes folders by their names and the files next to them, so check a folder before you remove it.

Sizes are the space used on disk: a hard-linked file counts once, and sparse or compressed files count what they occupy. On network shares, a total can still be larger than the space you get back. When some folders could not be read, click the notice at the bottom to list them.

## Inside WSL

Windows sees the disk of a WSL distribution as one large `ext4.vhdx` file. Shinku opens it: the map shows the Linux folders in it, with their builds and caches in red. To do that, Shinku runs a small scanner in the distribution as your user, and leaves nothing behind. It does not start a distribution that is not running, unless you click the button for it at the bottom.

A `.vhdx` file does not shrink when you delete files in it. **Rest of ext4.vhdx** is the space that it takes and does not use. To give that space back to Windows, stop WSL with `wsl --shutdown` and compact the file, for example with `diskpart` (`select vdisk file=...`, then `compact vdisk`).

## Install

Get the package for your system from the [latest release](https://github.com/denizguzel/shinku/releases/latest):

| System | Install | Run without installing |
|---|---|---|
| Windows 10 or 11, x64 | `Shinku-<version>-windows-x64-setup.exe` | `Shinku-<version>-windows-x64-portable.zip` |
| macOS 15 or later, Apple silicon | `Shinku-<version>-macos-arm64.dmg` | |
| Linux, x86-64 | `shinku_<version>_amd64.deb` | `Shinku-<version>-linux-x86_64.AppImage` |

`SHA256SUMS` in the same release has the hash of every file.

- **Windows:** the installer needs no administrator. The files are not signed, so SmartScreen can ask before the first start.
- **macOS:** drag Shinku to Applications. It is not notarized, so macOS blocks the first start: open **System Settings > Privacy & Security** and select **Open Anyway**.
- **Linux:** you need Wayland or X11, a Vulkan driver, and Ubuntu 24.04, Debian 13 or something as new. Install the package with `sudo apt install ./shinku_*_amd64.deb`, or make the AppImage executable and run it.

On Windows and Linux, the processor must support x86-64-v3 (Intel Haswell, AMD Zen or newer).

### Updates

Shinku asks GitHub for a newer release when it starts and every 12 hours. When there is one, **Update to** appears at the top. It downloads the new version, checks it against `SHA256SUMS` and puts it in place of the old one. **Restart to update** then starts it on the same folder. Nothing is downloaded before you click.

The `.deb` belongs to the package manager, so there the button opens the release page. It does the same when Shinku cannot write to its own folder.

### Command line

```sh
shinku                    # your user folder on Windows, the whole disk elsewhere
shinku ~/projects         # one folder
shinku / --time           # print a summary, without a window
shinku / --json           # print every cleanup item as JSON
shinku --version          # print the version
```

On Windows, use `Shinku.exe` with paths like `"D:\Projects"`. You can also drop a folder on it.

## Contribute

New apps for the table, bug reports and ideas are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) explains how to build and test Shinku.

If Shinku found you some space, a star helps others find it.

## License

[MIT](LICENSE)
