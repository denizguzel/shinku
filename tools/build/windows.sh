#!/bin/sh
# Builds dist/Shinku.exe from WSL with the Visual Studio Build Tools and Windows SDK installed on Windows.
# The exe gets an icon with a DEV tag. Set SHINKU_RELEASE=1 for the icon of released packages.
set -eu
cd "$(dirname "$0")/../.."
root=$PWD
ir=$root/ir-win
vs=${VCTOOLS:-$(ls -d /mnt/c/Program\ Files*/Microsoft\ Visual\ Studio/*/*/VC/Tools/MSVC/* 2>/dev/null | sort -V | tail -1)}
sdk=${WINSDK:-"/mnt/c/Program Files (x86)/Windows Kits/10"}
sdk_version=$(ls "$sdk/Include" | sort -V | tail -1)
[ -d "$vs/lib/x64" ] && [ -d "$sdk/Lib/$sdk_version" ] || { echo "Visual Studio C++ tools or the Windows SDK are missing" >&2; exit 1; }

rm -rf "$ir"
blood pkg fetch
blood build shinku.main --release --emit-ir --target x86_64-pc-windows-msvc -o "$ir"
tools/build/scanner.sh "$ir/scanner"
cd "$ir"
mkdir .obj
flags() { sed -n "s/^$1: //p" MANIFEST.txt; }
export IR_FLAGS="$(flags cflags)" C_FLAGS="$(flags native-cflags)" VS="$vs" SDK="$sdk" SDK_VERSION="$sdk_version"
jobs=$(nproc)
sed -n 's/^\([0-9]*-[^ ]*\.ll\) .*/\1/p' MANIFEST.txt | xargs -P "$jobs" -I {} sh -c 'exec clang -c $IR_FLAGS "$1" -o ".obj/$1.obj"' _ {}
sed -n 's/^native-src: \([^ ]*\) .*/\1/p' MANIFEST.txt | xargs -P "$jobs" -I {} sh -c '
    exec clang -c $C_FLAGS -Xmicrosoft-visualc-tools-root "$VS" -Xmicrosoft-windows-sdk-root "$SDK" -Xmicrosoft-windows-sdk-version "$SDK_VERSION" "$1" -o ".obj/$(basename "$1").obj"' _ {}
mkdir -p "$root/dist"
python3 "$root/tools/build/resources.py" blood0.res
# Visual C++'s runtime goes into the exe. The universal C runtime is part of Windows 10.
lld-link /nologo /Brepro /NODEFAULTLIB:libucrt /NODEFAULTLIB:msvcrt /NODEFAULTLIB:vcruntime /STACK:8388608 /OPT:REF /OPT:SAFEICF /DEBUG:NONE /MANIFEST:NO \
    /subsystem:windows /entry:mainCRTStartup "/libpath:$vs/lib/x64" "/libpath:$sdk/Lib/$sdk_version/um/x64" "/libpath:$sdk/Lib/$sdk_version/ucrt/x64" \
    "/out:$root/dist/Shinku.exe" .obj/*.obj blood0.res \
    kernel32.lib synchronization.lib bcrypt.lib ws2_32.lib legacy_stdio_definitions.lib libcmt.lib ucrt.lib libvcruntime.lib \
    d3d12.lib dxgi.lib dwrite.lib dcomp.lib dwmapi.lib imm32.lib ole32.lib oleaut32.lib dxguid.lib user32.lib gdi32.lib
ls -l "$root/dist/Shinku.exe"
