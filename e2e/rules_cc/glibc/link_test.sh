#!/usr/bin/env bash
# Before glibc 2.34, the provider of each symbol matters to the dynamic loader.
set -euo pipefail

check_imports() {
    local so="$1" imports symbol
    shift
    imports="$("$READELF" --dyn-syms "$so" | awk '$7 == "UND" {print $8}')"
    for symbol in "$@"; do
        grep -Fxq "$symbol" <<<"$imports" || {
            echo "$so missing import $symbol" >&2
            exit 1
        }
    done
}

check_needed() {
    local needed
    needed="$("$READELF" --dynamic "$1")"
    grep -Fq "Shared library: [$2]" <<<"$needed" || {
        echo "$1 missing dependency on $2" >&2
        exit 1
    }
}

for so in "$IO" "$THREADS" "$UNWIND_SHARED" "$LIBC_ONLY"; do
    needed="$("$READELF" --dynamic "$so")"
    if grep -E 'NEEDED.*lib(pthread|dl)\.so' <<<"$needed"; then
        echo "$so unexpectedly depends on pthread or dl" >&2
        exit 1
    fi
done

check_needed "$IO" liboverride.so
check_needed "$UNWIND_SHARED" libunwind.so.1
check_needed "$LIBUNWIND" libpthread.so.0
check_needed "$LIBUNWIND" libdl.so.2
check_needed "$LIBCXXABI" libpthread.so.0

# Unversioned imports are still unresolved. Only extracting the unwinder
# or explicitly requesting the libraries resolves the application's calls.
check_imports "$LIBC_ONLY" getpid@GLIBC_2.2.5 pthread_create dlopen
check_imports "$THREADS" pthread_create dlopen
check_imports "$UNWIND_SHARED" pthread_create dlopen
check_imports "$UNWIND_STATIC" pthread_create@GLIBC_2.2.5 dlopen@GLIBC_2.2.5
check_imports "$EXPLICIT" pthread_create@GLIBC_2.2.5 dlopen@GLIBC_2.2.5
