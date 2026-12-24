#!/bin/sh
# Tests a packaged Shinku on Linux or macOS: a scan, the categories and an offscreen frame.
#   tools/test/unix.sh COMMAND
set -eu
work=$(mktemp -d "$HOME/shinku-test.XXXXXX") # not in /tmp, which can be another volume or a hidden path
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/app/target" "$work/web/node_modules"
touch "$work/app/Cargo.toml"
echo '{}' > "$work/web/package.json"
head -c 2000000 /dev/zero | tr '\0' x > "$work/app/target/unit.o"
head -c 1000000 /dev/zero | tr '\0' x > "$work/web/node_modules/bundle.js"

"$1" "$work" --json > "$work.json"
python3 - "$work.json" <<'PY'
import json, sys
report = json.load(open(sys.argv[1], encoding="utf-8"))
found = {item["category"]: item["bytes"] for item in report["items"]}
assert report["files"] == 4 and found["Rust builds"] >= 2_000_000 and found["node_modules"] >= 1_000_000, report
PY
rm "$work.json"
# One frame of 2880 by 1800 pixels. It must not be a single color.
"$1" "$work" --render 2 2.03 10 > "$work/frame.bgra"
python3 - "$work/frame.bgra" <<'PY'
import sys
frame = open(sys.argv[1], "rb").read()
assert len(frame) == 2880 * 1800 * 4, len(frame)
assert len({frame[i : i + 4] for i in range(0, len(frame), 4004)}) > 5, "empty frame"
PY
echo "ok: $1"
