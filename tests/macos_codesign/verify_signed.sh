#!/usr/bin/env bash
# Verifies that the given Mach-O binary has an LC_CODE_SIGNATURE load command.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <llvm-objdump> <binary>" >&2
  exit 2
fi

objdump=$1
binary=$2

headers=$("$objdump" --macho --private-headers "$binary")
if ! grep -q "LC_CODE_SIGNATURE" <<<"$headers"; then
  echo "FAIL: $binary has no LC_CODE_SIGNATURE load command" >&2
  echo "$headers" >&2
  exit 1
fi

echo "OK: $binary is signed"
