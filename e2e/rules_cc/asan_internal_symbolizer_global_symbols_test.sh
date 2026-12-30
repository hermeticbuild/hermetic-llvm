#!/usr/bin/env bash
set -euo pipefail

# Extracted from the "Checking undefined symbols" step at the end of compiler-rt's
# lib/sanitizer_common/symbolizer/scripts/build_symbolizer.sh. The object may only have global
# symbols that global_symbols.txt lists, but needn't have all of them. Any other global, such as a
# COMDAT the application also has, can capture the application's own.
export LC_ALL=C
"$NM" -f posix -g "$OBJECT" | cut -f 1,2 -d ' ' | sort -u >"$TEST_TMPDIR/actual.txt"
# An empty bitcode merge also satisfies the allowlist. Require a real export.
if ! grep -Fxq '__sanitizer_symbolize_code T' "$TEST_TMPDIR/actual.txt"; then
  echo "Missing __sanitizer_symbolize_code definition in $OBJECT" >&2
  exit 1
fi
grep -Ev '^#|^$' "$GLOBAL_SYMBOLS" | sort -u >"$TEST_TMPDIR/expected.txt"
unexpected="$(comm -13 "$TEST_TMPDIR/expected.txt" "$TEST_TMPDIR/actual.txt")"
if [[ -n "$unexpected" ]]; then
  echo "Failed: unexpected symbols in $OBJECT:" >&2
  echo "$unexpected" >&2
  exit 1
fi
