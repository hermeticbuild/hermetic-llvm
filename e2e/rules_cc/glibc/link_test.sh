#!/usr/bin/env bash
# Check which libraries resolved the probes' symbols, including unresolved calls.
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

check_deplibs() {
    local libraries
    # Most members have no .deplibs section, which readelf warns about.
    libraries="$("$READELF" --string-dump=.deplibs "$1" 2>/dev/null |
        awk '/^\[/ {print $NF}' | LC_ALL=C sort -u)"
    [[ "$libraries" == "$2" ]] || {
        echo "$1 has unexpected dependent libraries: $libraries" >&2
        exit 1
    }
}

check_deplibs "$LIBUNWIND" $'dl\npthread'
check_deplibs "$LIBCXXABI" pthread
check_deplibs "$LIBCXX" $'pthread\nrt'

for so in "$IO_OLD" "$IO_NEW" "$THREADS_OLD" "$THREADS_NEW" "$UNWIND_SHARED" "$EXPLICIT_NEW" "$MIXED" "$LIBC_ONLY" "$OBSOLETE"; do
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

for so in "$THREADS_OLD" "$UNWIND_SHARED" "$LIBC_ONLY"; do
    check_unversioned "$so" pthread_create
    check_unversioned "$so" dlopen
done

needed="$("$READELF" --dynamic "$UNWIND_SHARED")"
grep -Fq 'Shared library: [libunwind.so.1]' <<<"$needed"
needed="$("$READELF" --dynamic "$LIBUNWIND_SO")"
grep -Fq 'Shared library: [libpthread.so.0]' <<<"$needed"
grep -Fq 'Shared library: [libdl.so.2]' <<<"$needed"
check_versions "$UNWIND_STATIC" 2.2.5
check_versions "$THREADS_NEW" 2.34
check_versions "$EXPLICIT_OLD" 2.2.5
check_versions "$EXPLICIT_NEW" 2.34
check_versions "$MIXED" 2.2.5
check_versions "$MIXED" 2.34
check_unversioned "$OBSOLETE" pthread_yield
