#!/bin/sh
# Packages a built Shinku for Linux, into release/: a .deb to install and an AppImage to run as it is.
#   packaging/linux.sh BINARY LICENSES    LICENSES is a folder with the licenses of what is linked in
set -eu
binary=$(realpath "$1")
licenses=$(realpath "$2")
cd "$(dirname "$0")/.."
version=$(tools/release/version.sh)
mkdir -p release
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
fetch() { # NAME URL SHA256
    curl -fsSL --retry 3 "$2" -o "$stage/$1"
    echo "$3  $stage/$1" | sha256sum -c -
}

root="$stage/root"
install -D "$binary" "$root/usr/bin/shinku"
install -Dm644 packaging/shinku.desktop "$root/usr/share/applications/shinku.desktop"
install -Dm644 assets/shinku.png "$root/usr/share/icons/hicolor/512x512/apps/shinku.png"
install -Dm644 LICENSE "$root/usr/share/doc/shinku/copyright"
install -m644 "$licenses"/* "$root/usr/share/doc/shinku/"
fetch wgpu-native-LICENSE.txt https://raw.githubusercontent.com/gfx-rs/wgpu-native/v29.0.1.1/LICENSE.MIT c7fea58d1cfe49634cd92e54fc10a9d871f4b275321a4cd8c09e449122caaeb4
install -m644 "$stage/wgpu-native-LICENSE.txt" "$root/usr/share/doc/shinku/"

cp -R "$root" "$stage/deb"
mkdir -p "$stage/deb/DEBIAN" "$stage/debian" && touch "$stage/debian/control"
depends=$(cd "$stage" && dpkg-shlibdeps -O deb/usr/bin/shinku 2>/dev/null | sed -n 's/^shlibs:Depends=//p')
cat > "$stage/deb/DEBIAN/control" <<CONTROL
Package: shinku
Version: $version
Architecture: amd64
Maintainer: Shinku <denizguzel@users.noreply.github.com>
Homepage: https://github.com/denizguzel/shinku
Section: utils
Priority: optional
Installed-Size: $(du -ks "$root" | cut -f1)
Depends: $depends, libvulkan1
Recommends: mesa-vulkan-drivers | vulkan-icd, libglib2.0-bin, xdg-utils, curl, git
Description: Disk explorer that shows what your tools can build again
 Shinku draws your disk as a map while it scans. Build output, caches and
 downloads that tools can make again are red.
CONTROL
dpkg-deb --root-owner-group --build "$stage/deb" "release/shinku_${version}_amd64.deb"

fetch appimagetool https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0
fetch runtime https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64 2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
# The two libraries that https://github.com/AppImage/pkg2appimage/blob/master/excludelist does not expect everywhere.
mkdir "$root/usr/lib"
for lib in libxkbcommon.so.0 libxcb-randr.so.0; do
    cp -L "$(ldd "$root/usr/bin/shinku" | awk -v lib=$lib '$1 == lib { print $3 }')" "$root/usr/lib/$lib"
done
# shellcheck disable=SC2016 # the loader expands $ORIGIN
patchelf --set-rpath '$ORIGIN/../lib' "$root/usr/bin/shinku"
ln -s usr/bin/shinku "$root/AppRun"
cp packaging/shinku.desktop assets/shinku.png "$root/"
chmod +x "$stage/appimagetool"
ARCH=x86_64 VERSION=$version APPIMAGE_EXTRACT_AND_RUN=1 "$stage/appimagetool" --no-appstream --runtime-file "$stage/runtime" \
    "$root" "release/Shinku-$version-linux-x86_64.AppImage"
