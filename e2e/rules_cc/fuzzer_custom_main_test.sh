#!/usr/bin/env bash

# --- begin runfiles.bash initialization v3 ---
set -uo pipefail; set +e; f=bazel_tools/tools/bash/runfiles/runfiles.bash
source "${RUNFILES_DIR:-/dev/null}/$f" 2>/dev/null || \
  source "$(grep -sm1 "^$f " "${RUNFILES_MANIFEST_FILE:-/dev/null}" | cut -f2- -d' ')" 2>/dev/null || \
  source "$0.runfiles/$f" 2>/dev/null || \
  source "$(grep -sm1 "^$f " "$0.runfiles_manifest" | cut -f2- -d' ')" 2>/dev/null || \
  source "$(grep -sm1 "^$f " "$0.exe.runfiles_manifest" | cut -f2- -d' ')" 2>/dev/null || \
  { echo >&2 "ERROR: cannot find $f"; exit 1; }
f=
set -e
# --- end runfiles.bash initialization v3 ---

set -euo pipefail

EXPECTED_OUTPUT="hello"

BIN="$(rlocation "$BINARY")"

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
