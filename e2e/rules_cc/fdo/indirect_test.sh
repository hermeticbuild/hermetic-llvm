#!/usr/bin/env bash
set -euo pipefail

# Workload a calls alpha once with weight 1. Workload z calls beta once with
# weight 3 and sorts second, so beta is new to the merged call site.
profile="$("$1" show --counts --ic-targets --function dispatch "$2")"
echo "$profile"
[[ "$profile" == *"Block counts: [4]"* ]]
grep -Eq '\[ *[0-9]+, alpha, +1 \]' <<<"$profile"
grep -Eq '\[ *[0-9]+, beta, +3 \]' <<<"$profile"
