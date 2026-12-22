#!/usr/bin/env bash
set -euo pipefail

# llvm-profdata succeeds and prints only comments for a count-only profile.
# Keep linker symbols, applying the target's prefix after stripping comments.
"$1" order "$2" | while IFS= read -r symbol; do
    case "$symbol" in
        ""|"#"*) continue ;;
    esac
    printf '%s%s\n' "$4" "$symbol"
done > "$3"

if [[ ! -s "$3" ]]; then
    echo "$2 contains no usable temporal traces. Generate it with --@llvm//config:fdo_instrumentation=ir_temporal." >&2
    exit 1
fi
