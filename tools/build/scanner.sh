#!/bin/sh
# Builds the small Linux scanner that Shinku.exe carries for WSL distributions (src/scan/inside.blood).
#   tools/build/scanner.sh OUT
# It is linked statically, so it does not depend on the C library of the distribution.
set -eu
cd "$(dirname "$0")/../.."
BLOOD_CC=$(tools/build/headless-cc.sh static)
export BLOOD_CC
blood build shinku.inside.main --release -o "$1"
