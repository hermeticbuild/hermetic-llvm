#!/usr/bin/env bash
set -euo pipefail

check_versions() {
    local symbol symbols
    symbols="$("$READELF" --dyn-syms "$1")"
    for symbol in pthread_create dlopen; do
        grep -Fq "UND $symbol@GLIBC_$2" <<<"$symbols" || {
            echo "$1 missing $symbol@GLIBC_$2" >&2
            exit 1
        }
    done
}

check_unversioned() {
    local symbols
    symbols="$("$READELF" --dyn-syms "$1")"
    grep -Eq "UND $2$" <<<"$symbols" || {
        echo "$1 unexpectedly resolved $2" >&2
        exit 1
    }
}

for so in "$EXPLICIT" "$MIXED" "$OBSOLETE"; do
    needed="$("$READELF" --dynamic "$so")"
    if grep -E 'NEEDED.*lib(pthread|dl)\.so' <<<"$needed"; then
        echo "$so unexpectedly depends on pthread or dl" >&2
        exit 1
    fi
done

check_versions "$EXPLICIT" 2.34
check_versions "$MIXED" 2.2.5
check_versions "$MIXED" 2.34
check_unversioned "$OBSOLETE" pthread_yield
