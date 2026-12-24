#!/bin/sh
# Tests how the Linux part of Shinku.exe deletes a folder, started the way that Windows starts it:
# tools/test/removal.sh SCANNER. It runs only on the machines of GitHub Actions. The places that must
# stay are in tests/guard_tests.blood, which only asks and never deletes.
set -eu
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "This test deletes for good. It runs only in GitHub Actions." >&2; exit 1; }
scanner=$(realpath "$1")
start=$(sed -n 's/^const START: str = "\(.*\)"$/\1/p' "$(dirname "$0")/../../src/scan/wsl.blood" | sed 's/\$\$/$/g; s/\\"/"/g')
[ -n "$start" ]
work=$(mktemp -d)
folder="$work/it's \"a\" & \$b/node_modules"
mkdir -p "$folder/x" "$work/keep"
echo a > "$folder/x/file"
echo b > "$work/keep/file"
ln -s "$work/keep" "$folder/link"
remove() { sh -c "$start" shinku --remove "$@" < "$scanner" || true; }
device=$(stat -c %d "$folder"); inode=$(stat -c %i "$folder"); seconds=$(stat -c %Y "$folder")
nanos=$(stat -c %.9Y "$folder" | sed 's/.*[.,]0*//'); nanos=${nanos:-0}
expect() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: $3"; exit 1; fi; }
[ "$(remove "$folder" "$device" $((inode + 1)) "$seconds" "$nanos")" != removed ]
expect 'another folder at the path stays' yes "$([ -f "$folder/x/file" ] && echo yes)"
[ "$(remove "$work/keep/../keep" "$device" "$inode" "$seconds" "$nanos")" != removed ]
expect 'an unclear path stays' yes "$([ -f "$work/keep/file" ] && echo yes)"
expect 'the folder goes' removed "$(remove "$folder" "$device" "$inode" "$seconds" "$nanos")"
expect 'all of it' no "$([ -e "$folder" ] && echo yes || echo no)"
expect 'what a link leads to stays' yes "$([ -f "$work/keep/file" ] && echo yes)"
