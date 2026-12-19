#!/bin/sh
# The macOS SDK repo holds copies instead of the package's symlinks.
set -eu
sysroot=$(readlink -f "$1")

symlinks=$(find "$sysroot" -type l)
if [ -n "$symlinks" ]; then
    echo "symlinks in the macOS SDK:" >&2
    echo "$symlinks" >&2
    exit 1
fi

frameworks=System/Library/Frameworks
# A symlink to a file, to a directory, and to a file through such a directory.
cmp "$sysroot/usr/include/pthread.h" "$sysroot/usr/include/pthread/pthread.h"
cmp "$sysroot/$frameworks/Foundation.framework/Headers/NSObject.h" \
    "$sysroot/$frameworks/Foundation.framework/Versions/C/Headers/NSObject.h"
cmp "$sysroot/$frameworks/Foundation.framework/Foundation.tbd" \
    "$sysroot/$frameworks/Foundation.framework/Versions/C/Foundation.tbd"
