#!/bin/sh
# Packages a built Shinku for macOS: a disk image in release/ with Shinku.app and a way to Applications.
#   packaging/macos.sh BINARY LICENSES    LICENSES is a folder with the licenses of what is linked in
set -eu
# Both paths are made absolute before the directory changes.
binary=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
licenses=$(cd "$2" && pwd)
cd "$(dirname "$0")/.."
version=$(tools/release/version.sh)
mkdir -p release
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

app="$stage/Shinku.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"
install -m 755 "$binary" "$app/Contents/MacOS/Shinku"
cp assets/shinku.icns LICENSE "$resources/"
cp "$licenses"/* "$resources/"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.denizguzel.shinku</string>
    <key>CFBundleName</key><string>Shinku</string>
    <key>CFBundleExecutable</key><string>Shinku</string>
    <key>CFBundleIconFile</key><string>shinku</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>LSMinimumSystemVersion</key><string>15.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
plutil -lint "$app/Contents/Info.plist"

# Apple silicon runs only signed code. An ad hoc signature is enough for that; Gatekeeper still asks.
codesign --force --sign - "$app"
codesign --verify --strict "$app"

ln -s /Applications "$stage/Applications"
hdiutil create -quiet -ov -fs HFS+ -format UDZO -volname "Shinku $version" -srcfolder "$stage" "release/Shinku-$version-macos-arm64.dmg"
