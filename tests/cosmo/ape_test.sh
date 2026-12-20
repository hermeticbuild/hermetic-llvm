#!/bin/sh
set -eu

ape="$TEST_SRCDIR/$TEST_WORKSPACE/$1"
test "$(head -c 8 "$ape")" = "MZqFpD='"
export TMPDIR="$TEST_TMPDIR"
before=$(cksum < "$ape")
output=$(/bin/sh "$ape" 2>&1) || { printf '%s\n' "$output" >&2; exit 1; }
if [ "$output" != "$EXPECTED_OUTPUT" ]; then
    printf "Expected <%s>, got <%s>\n" "$EXPECTED_OUTPUT" "$output" >&2
    exit 1
fi
test "$(cksum < "$ape")" = "$before"
