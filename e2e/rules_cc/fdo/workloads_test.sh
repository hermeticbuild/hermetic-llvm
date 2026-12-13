#!/usr/bin/env bash
set -euo pipefail

"$1"

# One call from the first workload and two from the second. For the
# shared library these counters live in a different image from main.
counts="$("$2" show --counts --function twice "$3")"
echo "$counts"
[[ "$counts" == *"Block counts: [3]"* ]]
