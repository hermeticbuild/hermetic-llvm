#!/usr/bin/env bash
set -euo pipefail

app=$1
release=$2
profile=$3
small=$4
large=$5
expected=$6

# The program must load a runfile and unwind a C++ exception in both runs.
for input in "$small" "$large"; do
    export EXPECTED_COUNT
    EXPECTED_COUNT=$(<"$input")
    original=$("$app" "$input")
    rewritten=$("$release" "$input")
    [[ -n "$original" && "$original" == "$rewritten" ]]
done

# BOLT adds a numeric suffix to local symbols after ThinLTO internalization.
awk -v n="$expected" '
    $2 ~ /^step(\/[0-9]+)?$/ && $5 ~ /^frequent(\/[0-9]+)?$/ { hot += $NF }
    $2 ~ /^step(\/[0-9]+)?$/ && $5 ~ /^uncommon(\/[0-9]+)?$/ { cold += $NF }
    END {
        print "frequent", hot, "uncommon", cold
        exit !(hot == n * 15 / 16 && cold == n / 16)
    }
' "$profile"

if [[ "${MEASURE:-}" == 1 ]]; then
    # Pair whole process latency with the time spent in the fixed-size loop.
    for i in {0..11}; do
        pair=("$app" "$release")
        if ((i % 2)); then pair=("$release" "$app"); fi
        for program in "${pair[@]}"; do
            start=$EPOCHREALTIME
            result=$("$program" bench)
            end=$EPOCHREALTIME
            [[ "$result" == "3433632269 "* ]]
            echo "sample $i $program $result $start $end"
        done
    done
fi
