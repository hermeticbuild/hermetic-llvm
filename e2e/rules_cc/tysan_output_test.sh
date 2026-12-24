#!/usr/bin/env bash
set -euo pipefail

EXPECTED_OUTPUT="ERROR: TypeSanitizer: type-aliasing-violation"

BIN="$(rlocation "$BINARY")" && [[ -n "$BIN" ]] || { echo "cannot find ${BINARY} in runfiles" >&2; exit 1; }

echo "Using binary: ${BIN}"
ls -l "${BIN}" 2>/dev/null || true

set +e
OUTPUT="$($BIN 2>&1)"
STATUS=$?
set -e

if [[ "$OUTPUT" == *"FATAL: TypeSanitizer: unsupported VMA range"* ]]; then
  echo "Skipping TypeSanitizer runtime check: unsupported VMA range on this environment."
  exit 0
fi

# Strip trailing newlines for consistency
trim() {
  # shellcheck disable=SC2001
  echo "$1" | sed 's/[[:space:]]*$//'
}

if [[ "$(trim "$OUTPUT")" == *"$(trim "$EXPECTED_OUTPUT")"* ]]; then
  echo "✅ Tysan output contains expected string."
else
  echo "❌ Tysan output does not contain expected string."
  echo
  echo "---- Expected ----"
  printf '%s\n' "$EXPECTED_OUTPUT"
  echo "---- Got ----"
  printf '%s\n' "$OUTPUT"
  echo "------------------"
  if [[ ${STATUS:-1} -ne 0 ]]; then
    exit "$STATUS"
  fi
  exit 1
fi
