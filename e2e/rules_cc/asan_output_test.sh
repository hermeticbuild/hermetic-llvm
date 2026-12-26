#!/usr/bin/env bash
set -euo pipefail

EXPECTED_OUTPUT="ERROR: AddressSanitizer: heap-use-after-free on address"
# A frame in the default "    #%n %p %F %L" format, e.g. "    #1 0x... in main file:line".
EXPECTED_SYMBOLIZED_FRAME="^ *#[0-9]+ 0x[0-9a-f]+ in main[ +]"

# compiler-rt expands %p and %b in the symbolizer path, so run from its directory.
SYMBOLIZER_DIR=.
if [[ -n "${ASAN_SYMBOLIZER_RUNFILE:-}" ]]; then
  SYMBOLIZER="$(rlocation "$ASAN_SYMBOLIZER_RUNFILE")" && [[ -x "$SYMBOLIZER" ]] || { echo >&2 "cannot find $ASAN_SYMBOLIZER_RUNFILE in runfiles"; exit 1; }
  SYMBOLIZER_DIR="${SYMBOLIZER%/*}"
  export ASAN_SYMBOLIZER_PATH="./${SYMBOLIZER##*/}"
fi
# The assertion below needs the default frame format; the last option wins.
export ASAN_OPTIONS="${ASAN_OPTIONS:+$ASAN_OPTIONS:}stack_trace_format=DEFAULT"

[[ $BIN == /* ]] || BIN=$PWD/$BIN # the cd below must not invalidate it

echo "Using binary: ${BIN}"
ls -l "${BIN}" 2>/dev/null || true

set +e
OUTPUT="$(cd "$SYMBOLIZER_DIR" && "$BIN" 2>&1)"
STATUS=$?
set -e

# Strip trailing newlines for consistency
trim() {
  # shellcheck disable=SC2001
  echo "$1" | sed 's/[[:space:]]*$//'
}

if [[ "$(trim "$OUTPUT")" == *"$(trim "$EXPECTED_OUTPUT")"* ]] && grep -Eq "$EXPECTED_SYMBOLIZED_FRAME" <<<"$OUTPUT"; then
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
