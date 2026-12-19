#!/bin/sh
set -eu

ape="$TEST_SRCDIR/$TEST_WORKSPACE/tests/cosmo/$1"
test "$(head -c 8 "$ape")" = "MZqFpD='"
export TMPDIR="$TEST_TMPDIR"
before=$(cksum < "$ape")
output=$(/bin/sh "$ape" 2>&1) || { printf '%s\n' "$output" >&2; exit 1; }
printf '%s\n' "$output"
test "$output" = "Cosmopolitan C and C++ TLS OK"
test "$(cksum < "$ape")" = "$before"
