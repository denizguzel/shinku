#!/bin/sh
# Prints the path of a clang for Linux builds.
#   headless-cc.sh           sees only the C library headers: enough for tests and scans, without a window
#   headless-cc.sh static    the same, and links the C library into the program
#   headless-cc.sh desktop   also has Wayland, X11, fonts and a static wgpu-native, for the app itself
# Blood's UI package pulls in every desktop header that it finds, and Blood only accepts headers under
# the compiler's own prefix. So each variant gets a prefix with copies of what it may see.
set -eu
kind=${1:-headless}
real=$(command -v "${CLANG:-clang}")
prefix="${XDG_CACHE_HOME:-$HOME/.cache}/shinku/cc-$kind"
if [ ! -x "$prefix/bin/clang" ]; then
    rm -rf "$prefix.new" && mkdir -p "$prefix.new/bin" "$prefix.new/include" "$prefix.new/lib"
    cp -RL "$("$real" -print-resource-dir)/include" "$prefix.new/include/clang"
    packages="libc6-dev linux-libc-dev"
    include="-isystem $prefix/include/clang -isystem $prefix/include/$(uname -m)-linux-gnu -isystem $prefix/include"
    extra=
    if [ "$kind" = static ]; then
        extra='
link=1
for arg in "$@"; do
    case $arg in -c|-S|-E|-M|-MM|-fsyntax-only) link= ;; esac
done
[ -z "$link" ] || set -- "$@" -static'
    fi
    if [ "$kind" = desktop ]; then
        packages="$packages libwayland-dev libxkbcommon-dev libxcb1-dev libxcb-randr0-dev libxcb-render0-dev libfreetype-dev libharfbuzz-dev libfontconfig-dev"
        include="$include -isystem $prefix/include/freetype2 -isystem $prefix/include/harfbuzz"
        zip="$prefix.new/wgpu.zip"
        curl -fsSL --retry 3 https://github.com/gfx-rs/wgpu-native/releases/download/v29.0.1.1/wgpu-linux-x86_64-release.zip -o "$zip"
        echo "95a4d90c071005a98d03eab348beaa6b07e16eb00d1dcdb9f8348f75eb97ec5a  $zip" | sha256sum -c - >&2
        python3 -m zipfile -e "$zip" "$prefix.new/wgpu"
        mv "$prefix.new/wgpu/include/webgpu" "$prefix.new/include/"
        mv "$prefix.new/wgpu/lib/libwgpu_native.a" "$prefix.new/lib/"
        # The UI names its libraries with inline assembly, which Blood refuses. Take its other branch
        # and name them here, except when clang only compiles.
        extra='
link=1
for arg in "$@"; do
    case $arg in
        -c|-S|-E|-M|-MM|-fsyntax-only) link= ;;
        */linux/*.c) set -- -U__ELF__ "$@" ;;
    esac
done
[ -z "$link" ] || set -- "$@" -fuse-ld=lld -L'$prefix'/lib -lwgpu_native -lwayland-client -lxkbcommon -lxcb -lxcb-randr -lharfbuzz -lfontconfig -lfreetype -ldl -lm'
    fi
    # shellcheck disable=SC2086 # one word per package
    dpkg -L $packages | grep '^/usr/include/.*\.h$' | tar cf - -h -T - 2>/dev/null | tar xf - -C "$prefix.new" --strip-components=1
    cat > "$prefix.new/bin/clang" <<WRAPPER
#!/bin/sh$extra
exec $real -Qunused-arguments -nostdinc $include "\$@"
WRAPPER
    chmod +x "$prefix.new/bin/clang"
    rm -rf "$prefix" && mv "$prefix.new" "$prefix"
fi
echo "$prefix/bin/clang"
