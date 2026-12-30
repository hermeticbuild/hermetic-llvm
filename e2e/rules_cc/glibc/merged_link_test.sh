#!/usr/bin/env bash
# glibc 2.34 serves both new and pre-merge references from libc.so.6.
set -euo pipefail

for so in "$EXPLICIT" "$MIXED" "$LIBUNWIND" "$LIBCXXABI"; do
    needed="$("$READELF" --dynamic "$so")"
    if grep -E 'NEEDED.*lib(pthread|dl)\.so' <<<"$needed"; then
        echo "$so unexpectedly depends on pthread or dl" >&2
        exit 1
    fi
done

check_versions() {
    local so="$1" imports symbol
    imports="$("$READELF" --dyn-syms "$so" | awk '$7 == "UND" {print $8}')"
    for symbol in pthread_create dlopen; do
        grep -Fxq "$symbol@GLIBC_$2" <<<"$imports" || {
            echo "$so missing $symbol@GLIBC_$2" >&2
            exit 1
        }
    done
}

check_versions "$EXPLICIT" 2.34
check_versions "$MIXED" 2.34
check_versions "$MIXED" 2.2.5

exports="$("$READELF" --dyn-syms "$LIBC" | awk '$7 != "UND" {print $8}')"
if grep -E '_GLIBC_[0-9]' <<<"$exports"; then
    echo "$LIBC exports private symbol version labels" >&2
    exit 1
fi

# A single @ keeps pthread_yield available to old binaries only.
if [[ "$(grep -E '^pthread_yield(@|$)' <<<"$exports")" != pthread_yield@GLIBC_2.2.5 ]]; then
    echo "$LIBC must export only the compatibility version of pthread_yield" >&2
    exit 1
fi
