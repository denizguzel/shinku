#!/bin/sh
# Starts a release: sets the version, tags it and pushes. CI builds, tests and publishes the packages.
#   tools/release/release.sh 0.2.0
set -eu
cd "$(dirname "$0")/../.."
version=${1:-}
file=src/update/version.blood
echo "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "Usage: tools/release/release.sh MAJOR.MINOR.PATCH" >&2; exit 2; }
[ "$(git branch --show-current)" = master ] || { echo "Releases come from master" >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Commit or stash your changes first" >&2; exit 1; }
git fetch -q --tags origin master
[ "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)" ] || { echo "master differs from origin/master" >&2; exit 1; }
if git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then echo "v$version exists already" >&2; exit 1; fi

if [ "$(tools/release/version.sh)" != "$version" ]; then
    sed -i.bak "s/^\(pub const VERSION: str = \)\".*\"$/\1\"$version\"/" "$file" && rm "$file.bak"
    git commit -q -m "Release $version" -- "$file"
fi
git tag -a "v$version" -m "Shinku $version"
git push --atomic origin master "v$version"
echo "Follow the build: https://github.com/denizguzel/shinku/actions"
