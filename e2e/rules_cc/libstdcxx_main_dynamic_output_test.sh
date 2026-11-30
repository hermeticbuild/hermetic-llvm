#!/usr/bin/env bash
set -euo pipefail

EXPECTED_OUTPUT="Hello, World!"

BIN="$BINARY"

if [[ ! -x "$BIN" && -n "${RUNFILES_DIR:-}" ]]; then
  if [[ -x "${RUNFILES_DIR}/${BIN}" ]]; then
    BIN="${RUNFILES_DIR}/${BIN}"
  elif [[ -x "${RUNFILES_DIR}/_main/${BIN}" ]]; then
    BIN="${RUNFILES_DIR}/_main/${BIN}"
  fi
fi

if [[ ! -x "$BIN" ]]; then
  echo "libstdc++ dynamic binary is not executable: ${BIN}"
  exit 1
fi

set +e
OUTPUT="$("${BIN}" 2>&1)"
STATUS="$?"
set -e

if [[ "$STATUS" -ne 0 ]]; then
  echo "libstdc++ dynamic binary failed with exit code ${STATUS}: ${BIN}"
  echo
  echo "---- Output ----"
  printf '%s\n' "$OUTPUT"
  echo "----------------"
  exit "$STATUS"
fi

trim() {
  # shellcheck disable=SC2001
  echo "$1" | sed 's/[[:space:]]*$//'
}

if [[ "$(trim "$OUTPUT")" != "$(trim "$EXPECTED_OUTPUT")" ]]; then
  echo "libstdc++ dynamic output does not match expected string."
  echo
  echo "---- Expected ----"
  printf '%s\n' "$EXPECTED_OUTPUT"
  echo "---- Got ----"
  printf '%s\n' "$OUTPUT"
  echo "------------------"
  exit 1
fi

# A system libstdc++ can also print the expected output. Verify the dynamic
# loader selects the configured source-built runtime instead of a system one.
RUNTIME="${EXPECTED_RUNTIME:-}"
if [[ ! -f "$RUNTIME" && -n "${RUNFILES_DIR:-}" ]]; then
  if [[ -f "${RUNFILES_DIR}/${RUNTIME}" ]]; then
    RUNTIME="${RUNFILES_DIR}/${RUNTIME}"
  elif [[ -f "${RUNFILES_DIR}/_main/${RUNTIME}" ]]; then
    RUNTIME="${RUNFILES_DIR}/_main/${RUNTIME}"
  fi
fi
if [[ ! -f "$RUNTIME" ]]; then
  echo "expected libstdc++ runtime is not available: ${RUNTIME}" >&2
  exit 1
fi
TRACE="$(LD_TRACE_LOADED_OBJECTS=1 "${BIN}" 2>&1)"
LOADED="$(printf '%s\n' "$TRACE" | awk '$1 == "libstdc++.so.6" && $2 == "=>" {
  path = substr($0, index($0, "=>") + 2)
  sub(/^[[:space:]]+/, "", path)
  sub(/[[:space:]]+\(0x[[:xdigit:]]+\)[[:space:]]*$/, "", path)
  print path
}')"
if [[ -z "$LOADED" || ! -f "$LOADED" ]]; then
  echo "libstdc++ dynamic consumer did not resolve its C++ runtime: ${BIN}" >&2
  printf '%s\n' "$TRACE" >&2
  exit 1
fi
if ! cmp -s -- "$LOADED" "$RUNTIME"; then
  echo "libstdc++ dynamic consumer loaded a different C++ runtime: ${LOADED}; expected ${RUNTIME}" >&2
  printf '%s\n' "$TRACE" >&2
  exit 1
fi
