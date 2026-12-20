#!/usr/bin/env bash
set -euo pipefail

# llvm-profdata succeeds and prints only comments for a count-only profile.
# Keep linker symbols, applying the target's prefix after stripping comments.
"$1" order "$2" | awk -v prefix="$4" '
    /^#/ || !NF { next }
    {
        # Objective-C method names already use their Mach-O spelling.
        name = ($0 ~ /^[+-]\[/ ? "" : prefix) $0
        if (!seen[name]++) print name
    }
' > "$3"

if [[ ! -s "$3" ]]; then
    echo "$2 contains no usable temporal traces. Generate it with --@llvm//config:fdo_instrumentation=ir_temporal." >&2
    exit 1
fi
