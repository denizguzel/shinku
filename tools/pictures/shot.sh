#!/bin/sh
# Takes a picture of dist/Shinku.exe from WSL, without showing it or using the mouse:
# tools/pictures/shot.sh OUT.png [FOLDER [X,Y ...]] clicks the points one after another before the picture.
set -eu
[ $# -ge 1 ] || { sed -n 2,3p "$0" >&2; exit 2; }
here=$(cd "$(dirname "$0")/../.." && pwd)
out=$1
folder=${2:-C:/Users}
shift; [ $# -eq 0 ] || shift
clicks=
for at in "$@"; do clicks="$clicks \$w.Click($at); Start-Sleep -Milliseconds 2500;"; done
cd "$here"
root=$(wslpath -w "$here")
temp=$(wslpath "$(cmd.exe /c 'echo %TEMP%' 2>/dev/null | tr -d '\r')")
# Windows can start an old copy of an exe that changed on the WSL disk, so it gets a new file.
exe=shinku-shot-$$.exe
cp dist/Shinku.exe "$temp/$exe"
# The exe is busy for a moment after its window closed.
trap 'for _ in 1 2 3 4 5; do rm -f "$temp/$exe" 2>/dev/null && break; sleep 0.4; done' EXIT
cd /mnt/c
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "
\$ErrorActionPreference = 'Stop'
. '$root\\tools\\test\\hidden-window.ps1'
\$w = Open-TestWindow \"\$env:TEMP\\$exe\" '\"$folder\"'
try { Start-Sleep -Seconds ${SHOT_WAIT:-8}; $clicks Save-Shot \$w \"\$env:TEMP\\shinku-shot.png\"; \$w.Scale } finally { \$w.Dispose() }"
cd "$here"
mv "$temp/shinku-shot.png" "$out"
