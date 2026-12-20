#!/usr/bin/env bash
# Check the library requests emitted by LLVM's Linux runtime objects.
set -euo pipefail

check_deplibs() {
    local archive="$1" libraries library
    shift
    # readelf warns for every archive member without a .deplibs section.
    libraries="$("$READELF" --string-dump=.deplibs "$archive" 2>/dev/null |
        awk '/^\[/ {print $NF}')"
    for library in "$@"; do
        grep -Fxq "$library" <<<"$libraries" || {
            echo "$archive is missing $library in .deplibs" >&2
            exit 1
        }
    done
}

check_deplibs "$LIBUNWIND" dl pthread
check_deplibs "$LIBCXXABI" pthread
check_deplibs "$LIBCXX" pthread rt
