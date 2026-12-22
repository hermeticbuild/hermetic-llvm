#!/usr/bin/env bash
set -euo pipefail

EXPECTED_OUTPUT="hello"

BIN="$BINARY"
if [[ ! -x "$BIN" && -n "${RUNFILES_DIR:-}" ]]; then
  if [[ -x "${RUNFILES_DIR}/${BIN}" ]]; then
    BIN="${RUNFILES_DIR}/${BIN}"
  elif [[ -x "${RUNFILES_DIR}/_main/${BIN}" ]]; then
    BIN="${RUNFILES_DIR}/_main/${BIN}"
  fi
fi

TMPDIR="$(mktemp -d)"
trap 'rm -rf "${TMPDIR}"' EXIT

CORPUS_DIR="${TMPDIR}/corpus"
mkdir "${CORPUS_DIR}"
printf '%s' "${EXPECTED_OUTPUT}" >"${CORPUS_DIR}/seed"

MARKER="${TMPDIR}/marker.txt"
OUTPUT="${TMPDIR}/observed.txt"
CUSTOM_MAIN_MARKER="${MARKER}" LLVM_FUZZER_OUTPUT="${OUTPUT}" "${BIN}" -runs=1 "${CORPUS_DIR}"

if [[ "$(cat "${MARKER}" 2>/dev/null)" != "custom main" ]]; then
  echo "Custom main did not run."
  exit 1
fi

if [[ "$(cat "${OUTPUT}" 2>/dev/null)" != "${EXPECTED_OUTPUT}" ]]; then
  echo "LLVMFuzzerTestOneInput did not receive the corpus input."
  exit 1
fi

echo "Custom main ran and LLVMFuzzerRunDriver passed the corpus input."
