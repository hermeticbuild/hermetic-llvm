#!/usr/bin/env bash
set -euo pipefail

if [[ ! -s "${DWP}" ]]; then
  echo "missing or empty fission debug package: ${DWP}" >&2
  exit 1
fi

"${DWARFDUMP}" --verify "${DWP}"
