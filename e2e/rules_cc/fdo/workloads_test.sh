#!/usr/bin/env bash
set -euo pipefail

"$1"

# One call from the first workload and two from the second. For the
# shared library these counters live in a different image from main.
counts="$("$2" show --counts --function twice "$3")"
echo "$counts"
# IR reports the only block of twice. Frontend instrumentation reports its entry count.
[[ "$counts" == *"Block counts: [3]"* || "$counts" == *"Function count: 3"$'\n'* ]]
