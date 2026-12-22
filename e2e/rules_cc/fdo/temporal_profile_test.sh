#!/usr/bin/env bash
set -euo pipefail

"$3"

# Both workloads contribute their first calls and ordinary execution counts.
profile="$("$1" show --counts --function twice --temporal-profile-traces "$2")"
echo "$profile"
[[ "$profile" == *"Block counts: [3]"* ]]
[[ "$profile" == *"Temporal Profile Traces (samples=2 seen=2)"* ]]
[[ "$profile" == *"Temporal Profile Trace 0"*"twice"*"Temporal Profile Trace 1"*"twice"* ]]
