#!/usr/bin/env bash
# Verifies that the given binary is a dynamically linked PIE ELF: ELF type DYN
# (PIE) and a PT_INTERP program header (loaded by the dynamic linker).
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <readelf> <binary>" >&2
  exit 2
fi

readelf=$1
binary=$2

if [[ ! -x "$readelf" ]]; then
  echo "FAIL: readelf $readelf is not executable" >&2
  exit 1
fi

if [[ ! -e "$binary" ]]; then
  echo "FAIL: $binary does not exist" >&2
  exit 1
fi

header=$("$readelf" -h "$binary")
if ! grep -qE "Type:[[:space:]]+DYN" <<<"$header"; then
  echo "FAIL: $binary is not PIE (ELF type != DYN)" >&2
  echo "$header" >&2
  exit 1
fi

segments=$("$readelf" -l "$binary")
if ! grep -qE "INTERP" <<<"$segments"; then
  echo "FAIL: $binary has no PT_INTERP segment (not dynamically linked)" >&2
  echo "$segments" >&2
  exit 1
fi

echo "OK: $binary is dynamic PIE"
