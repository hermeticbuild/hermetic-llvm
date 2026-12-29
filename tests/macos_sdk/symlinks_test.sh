#!/bin/sh
# Usage: symlinks_test.sh <sysroot> [<path that led through a symlink> <path of the file>]...
set -eu
sysroot=$(readlink -f "$1")
shift

# For a tar SDK, sysroot/BUILD.bazel is a symlink that the repository rule makes,
# not one from the SDK.
symlinks=$(cd "$sysroot" && find . -type l ! -path ./BUILD.bazel)
if [ -n "$symlinks" ]; then
    echo "symlinks in the macOS SDK:" >&2
    echo "$symlinks" >&2
    exit 1
fi

while [ $# -gt 0 ]; do
    cmp "$sysroot/$1" "$sysroot/$2"
    shift 2
done
