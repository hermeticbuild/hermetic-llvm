#!/usr/bin/env bash
# Sources the test script $1 of the test's root package, with BIN set to the
# runfile named by the rlocationpath in $BINARY.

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

BIN="$(rlocation "$BINARY")" && [[ -n "$BIN" ]] || { echo >&2 "cannot find $BINARY in runfiles"; exit 1; }
script="$(rlocation "$TEST_WORKSPACE/$1")" && [[ -n "$script" ]] || { echo >&2 "cannot find $1 in runfiles"; exit 1; }
set +e # the script sets its own shell options
source "$script"
