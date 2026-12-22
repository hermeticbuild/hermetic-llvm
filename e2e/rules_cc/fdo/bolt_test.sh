#!/usr/bin/env bash
set -euo pipefail

"$1"
"$2"
"$3"

# ThinLTO may internalize twice, in which case BOLT appends a numeric suffix.
# In the dynamically linked FDO driver the call goes through twice@PLT.
check_calls() {
    awk -v expected="$2" '
        $2 == "main" && $5 ~ /^twice(\/[0-9]+|@PLT)?$/ { calls += $NF }
        END { exit calls != expected }
    ' "$1"
}

check_calls "$4" 3
check_calls "$5" 1
awk '$2 == "main" && $5 ~ /^mark(\/[0-9]+)?$/ { calls += $NF }
     END { exit calls != 4 }' "$6"
LC_ALL=C sort -c "$4"
LC_ALL=C sort -c "$5"
