#!/usr/bin/env bash
set -euo pipefail

# Both kinds of link consume the same library. Only the LTO link can inline
# the C function into its C++ caller and eliminate the out-of-line definition.
"$READELF" -SW "$ARCHIVE" | grep -F .llvm.lto
for binary in "$TOOL" "$NATIVE_TEST" "$MARKER_ONLY"; do
    "$NM" -j --defined-only "$binary" | grep -Fx fat_lto_answer
done

symbols="$("$NM" -j --defined-only "$RELEASE")"
grep -Fx main <<< "$symbols"
if grep -Fx fat_lto_answer <<< "$symbols"; then
    echo "Release link retained the native call to fat_lto_answer" >&2
    exit 1
fi
