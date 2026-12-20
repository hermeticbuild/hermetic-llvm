#!/usr/bin/env bash
# A nonempty profile can still be missing the child's call.
set -euo pipefail
"$1" show --counts --function mark "$2" | grep -E 'Block counts: \[2\]|Function count: 2$'
