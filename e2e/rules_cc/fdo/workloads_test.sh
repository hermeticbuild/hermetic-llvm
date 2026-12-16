#!/usr/bin/env bash
set -euo pipefail

"$1"

# One call from the first workload and two from the second. For the
# shared library these counters live in a different image from main.
# TWICE overrides the total when the workloads are weighted.
twice="${TWICE:-3}"
counts="$("$2" show --counts --function twice "$3")"
echo "$counts"
# IR reports the only block of twice. Frontend instrumentation reports its entry count.
[[ "$counts" == *"Block counts: [$twice]"* || "$counts" == *"Function count: $twice"$'\n'* ]]

if [[ $# == 4 ]]; then
    # Both workloads pass positive inputs. The same branch is taken in
    # opposite directions in the two inlined copies of adjust.
    base="$("$2" show --counts --function adjust "$3")"
    first="$("$2" show --showcs --counts --function first "$4")"
    second="$("$2" show --showcs --counts --function second "$4")"
    echo "$base" "$first" "$second"
    [[ "$base" == *"Block counts: [3, 3]"* ]]
    [[ "$first" == *"Block counts: [3, 0]"* ]]
    [[ "$second" == *"Block counts: [0, 3]"* ]]
fi
