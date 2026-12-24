#!/bin/sh
# Prints the version of Shinku, which is set in src/update/version.blood.
sed -n 's/^pub const VERSION: str = "\(.*\)"$/\1/p' "$(dirname "$0")/../../src/update/version.blood"
