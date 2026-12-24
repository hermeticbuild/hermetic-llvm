#!/usr/bin/env bash
set -euo pipefail

EXPECTED_OUTPUT="ERROR: AddressSanitizer: heap-use-after-free on address"
EXPECTED_SYMBOLIZED_FRAME="in main"

[[ -z "${ASAN_SYMBOLIZER_PATH:-}" ]] || export ASAN_SYMBOLIZER_PATH="$(rlocation "$ASAN_SYMBOLIZER_PATH")"

echo "Using binary: ${BIN}"
ls -l "${BIN}" 2>/dev/null || true

set +e
OUTPUT="$("$BIN" 2>&1)"
STATUS=$?
set -e

# Strip trailing newlines for consistency
trim() {
  # shellcheck disable=SC2001
  echo "$1" | sed 's/[[:space:]]*$//'
}

if [[ "$(trim "$OUTPUT")" == *"$(trim "$EXPECTED_OUTPUT")"* && "$OUTPUT" == *"$EXPECTED_SYMBOLIZED_FRAME"* ]]; then
  echo "✅ ASan output contains the expected error and symbolized frame."
else
  echo "❌ ASan output does not contain the expected error and symbolized frame."
  echo
  echo "---- Expected ----"
  printf '%s\n' "$EXPECTED_OUTPUT"
  printf '%s\n' "$EXPECTED_SYMBOLIZED_FRAME"
  echo "---- Got ----"
  printf '%s\n' "$OUTPUT"
  echo "------------------"
  if [[ ${STATUS:-1} -ne 0 ]]; then
    exit "$STATUS"
  fi
  exit 1
fi
