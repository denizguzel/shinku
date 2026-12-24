#!/bin/sh
# Lets an AppImage or an app bundle update itself to a made-up release that holds PACKAGE, and checks
# that a package with a wrong checksum changes nothing.
#   tools/test/update.sh TARGET PACKAGE
set -eu
target=$(realpath "$1")
package=$(realpath "$2")
case $target in *.app) program="$target/Contents/MacOS/Shinku" ;; *) program=$target ;; esac
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
name=$(basename "$package" | sed "s/$("$(dirname "$0")/../release/version.sh")/99.0.0/")
cp "$package" "$work/$name"
identity() { ls -di "$program"; }
before=$(identity)

echo "$(printf %064d 0)  $name" > "$work/SHA256SUMS"
if "$program" / --update 99.0.0 "file://$work"; then echo "A wrong checksum was accepted" >&2; exit 1; fi
[ "$(identity)" = "$before" ] && [ ! -e "$target.update" ] && [ ! -e "$target.update-old" ]

if command -v sha256sum > /dev/null; then sum=$(sha256sum "$package"); else sum=$(shasum -a 256 "$package"); fi
echo "${sum%% *}  $name" > "$work/SHA256SUMS"
"$program" / --update 99.0.0 "file://$work"
[ "$(identity)" != "$before" ] && [ ! -e "$target.update" ] && [ -e "$target.update-old" ]
rm -rf "$target.update-old"
"$program" --version
echo "ok: $target updated itself"
