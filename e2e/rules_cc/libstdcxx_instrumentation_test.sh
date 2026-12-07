#!/usr/bin/env bash
set -euo pipefail

# Linking compiler-rt is not enough: both GCC C++ runtime linkage variants
# must contain compiler-inserted references to their requested sanitizer.
"$NM" --undefined-only "$STATIC" >"$TEST_TMPDIR/static.nm"
"$NM" --dynamic --undefined-only "$SHARED" >"$TEST_TMPDIR/shared.nm"
for linkage in static shared; do
  if ! grep -E " __${SANITIZER}_[[:alnum:]_]+$" "$TEST_TMPDIR/$linkage.nm"; then
    echo "$linkage libstdc++ lost $SANITIZER instrumentation" >&2
    exit 1
  fi
done
