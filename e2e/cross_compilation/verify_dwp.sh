#!/usr/bin/env bash
# Usage: verify_dwp.sh <llvm-dwarfdump> <dwp> <expected file format> <output>
#
# Checks that the package is valid, has the expected format and byte order,
# and holds the hello.c compile unit, so that an empty package cannot pass.
set -euo pipefail

dwarfdump=$1
dwp=$2
format=$3
out=$4

fail() {
  echo "$dwp: $1" >&2
  cat "$out" >&2
  exit 1
}

{
  "$dwarfdump" --verify "$dwp"
  "$dwarfdump" --debug-cu-index "$dwp"
} >"$out" 2>&1 || fail "llvm-dwarfdump failed"

grep -q "file format ${format}\$" "$out" || fail "not in ${format} format"
grep -q '^No errors\.$' "$out" || fail "verification reported errors"
grep -q 'units = 1,' "$out" || fail "CU index does not hold one unit"
grep -q 'Verifying unit: 1 / 1, "hello.c"' "$out" || fail "missing the hello.c unit"
