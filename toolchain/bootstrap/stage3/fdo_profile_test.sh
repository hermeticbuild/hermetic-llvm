#!/usr/bin/env bash
set -euo pipefail

# The Clang driver can write a valid profile even if LLD exits without flushing.
covered="$("$1" show --covered "$2")"
for symbol in _Z10clang_main _Z8lld_main _ZN3lld3elf4linkE; do
    if [[ "$covered" != *"$symbol"* ]]; then
        echo "Missing execution counts for $symbol" >&2
        exit 1
    fi
done
