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

for so in "$IO_OLD" "$IO_NEW" "$THREADS_NEW" "$EXPLICIT" "$MIXED" "$LIBC_ONLY" "$OBSOLETE"; do
    needed="$("$READELF" --dynamic "$so")"
    if grep -E 'NEEDED.*lib(pthread|dl)\.so' <<<"$needed"; then
        echo "$so unexpectedly depends on pthread or dl" >&2
        exit 1
    fi
done

for so in "$IO_OLD" "$IO_NEW"; do
    needed="$("$READELF" --dynamic "$so")"
    grep -Fq 'Shared library: [liboverride.so]' <<<"$needed" || {
        echo "$so lost the user's getpid implementation" >&2
        exit 1
    }
done

check_versions "$THREADS_OLD" 2.2.5
check_versions "$THREADS_NEW" 2.34
check_versions "$EXPLICIT" 2.34
check_versions "$MIXED" 2.2.5
check_versions "$MIXED" 2.34
check_unversioned "$LIBC_ONLY" pthread_create
check_unversioned "$LIBC_ONLY" dlopen
check_unversioned "$OBSOLETE" pthread_yield
