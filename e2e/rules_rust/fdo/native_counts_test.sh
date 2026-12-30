#!/usr/bin/env bash
# Check the linked runtime recorded the C call.
set -euo pipefail
"$1" show --counts --function native_value "$2" | grep -E 'Block counts: \[1\]|Function count: 1$'
