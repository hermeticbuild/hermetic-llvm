#!/usr/bin/env bash
# Usage: verify_dwp_byte_order.sh <llvm-mc> <llvm-dwp> <llvm-dwarfdump> <unit.s> <output>
#
# Packages an empty big-endian .dwo with a little-endian one, and checks that
# the package is little-endian and holds the unit. Then checks that llvm-dwp
# rejects units in both byte orders, and that it leaves out the abbreviations of
# an input without units, which would shift those of the next input. An input
# whose units are in a section llvm-dwp does not read is an error.
set -euo pipefail

mc=$1
dwp=$2
dwarfdump=$3
unit=$4
out=$5

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "$1" >&2
  cat "$out" >&2
  exit 1
}

: >"$tmp/empty.s"
printf '.section .debug_abbrev.dwo,"e",@progbits\n.byte 1, 52, 0, 3, 8, 0, 0, 0\n' >"$tmp/abbrev.s"
"$mc" --triple=powerpc64le-unknown-linux --filetype=obj "$tmp/abbrev.s" -o "$tmp/abbrev.dwo"
"$mc" --triple=powerpc64-unknown-linux --filetype=obj "$tmp/empty.s" -o "$tmp/empty-be.dwo"
"$mc" --triple=powerpc64-unknown-linux --filetype=obj "$unit" -o "$tmp/be.dwo"
"$mc" --triple=powerpc64le-unknown-linux --filetype=obj "$unit" -o "$tmp/le.dwo"

{
  "$dwp" "$tmp/empty-be.dwo" "$tmp/le.dwo" -o "$tmp/le.dwp"
  "$dwarfdump" --verify "$tmp/le.dwp"
  "$dwarfdump" --debug-cu-index "$tmp/le.dwp"
} >"$out" 2>&1 || fail "packaging an empty big-endian .dwo first failed"

grep -q 'file format elf64-powerpcle$' "$out" || fail "the package is not little-endian"
grep -q '^No errors\.$' "$out" || fail "verification reported errors"
grep -q 'units = 1,' "$out" || fail "CU index does not hold one unit"
grep -q 'Verifying unit: 1 / 1, "a.c"' "$out" || fail "missing the a.c unit"

if "$dwp" "$tmp/le.dwo" "$tmp/be.dwo" -o "$tmp/mixed.dwp" >>"$out" 2>&1; then
  fail "llvm-dwp accepted units in both byte orders"
fi
grep -q 'error: incompatible byte order: .*be.dwo and .*le.dwo$' "$out" ||
  fail "llvm-dwp did not report the byte order conflict"

{
  "$dwp" "$tmp/abbrev.dwo" "$tmp/le.dwo" -o "$tmp/abbrev.dwp"
  "$dwarfdump" --debug-info "$tmp/abbrev.dwp"
} >"$out" 2>&1 || fail "packaging an input without units first failed"
grep -q 'DW_TAG_compile_unit$' "$out" || fail "the unit uses the abbreviations of the input without units"

printf '.section .zdebug_info.dwo,"e",@progbits\n.byte 0\n' >"$tmp/zdebug.s"
"$mc" --triple=powerpc64le-unknown-linux --filetype=obj "$tmp/zdebug.s" -o "$tmp/zdebug.dwo"
if "$dwp" "$tmp/zdebug.dwo" "$tmp/le.dwo" -o "$tmp/zdebug.dwp" >>"$out" 2>&1; then
  fail "llvm-dwp accepted an input whose units it cannot read"
fi
grep -q 'error: no supported debug info section in file: .*zdebug.dwo$' "$out" ||
  fail "llvm-dwp did not report the unreadable units"

# The output above names the temporary directory.
echo PASS >"$out"
