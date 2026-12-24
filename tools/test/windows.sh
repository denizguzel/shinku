#!/bin/sh
# Tests dist/Shinku.exe on this PC from WSL: tools/build/windows.sh && tools/test/windows.sh
# Nothing appears on the screen, and the mouse and keyboard stay yours. Screenshots go to dist/shots.
set -eu
cd "$(dirname "$0")/../.."
home=$(cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r')
name=shinku-test-$$
work=$(wslpath "$home")/$name
# Windows tests need a folder on a Windows disk, outside AppData.
mkdir "$work" "$work/work" "$work/tools"
clean() { (cd /mnt/c && cmd.exe /c rmdir /s /q "$home\\$name") || echo "Could not remove $work" >&2; }
trap clean EXIT
cp dist/Shinku.exe "$work/"
cp tools/test/hidden-window.ps1 tools/test/window.ps1 tools/test/scans.ps1 "$work/tools/"
run() { (cd "$work" && powershell.exe -NoProfile -ExecutionPolicy Bypass -File "tools/$1" -Exe Shinku.exe "$2" "$3") > "$work/$1.log" 2>&1; }
run scans.ps1 -Work work & scans=$!
run window.ps1 -Shots shots & window=$!
failed=0
wait $scans || failed=1
wait $window || failed=1
tr -d '\r' < "$work/scans.ps1.log"
tr -d '\r' < "$work/window.ps1.log"
mkdir -p dist/shots
cp "$work"/shots/*.png dist/shots/ 2>/dev/null || true
[ $failed = 0 ] && echo "All Windows tests passed" || { echo "Windows tests failed" >&2; exit 1; }
