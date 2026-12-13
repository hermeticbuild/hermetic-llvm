#!/usr/bin/env bash
set -euo pipefail

"$1"
"$2"
profdata="$3"
shift 3

for profile in "$@"; do
  counts="$("$profdata" show --counts --function twice "$profile")"
  echo "$counts"
  # One call from the first workload and two from the second. For the
  # shared library these counters live in a different image from main.
  [[ "$counts" == *"Block counts: [3]"* ]]
done
