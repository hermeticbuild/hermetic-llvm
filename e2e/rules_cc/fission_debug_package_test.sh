#!/usr/bin/env bash
set -euo pipefail

if [[ ! -s "${DWP}" ]]; then
  echo "missing or empty fission debug package: ${DWP}" >&2
  exit 1
fi

for section in .debug_cu_index .debug_info.dwo; do
  if ! LC_ALL=C grep -a -F -q "${section}" "${DWP}"; then
    echo "fission debug package is missing ${section}: ${DWP}" >&2
    exit 1
  fi
done

# Bazel 8 may schedule a shell test on a different CPU from its data.
# The DWP checks above apply to every target.
target_cpu="$1"
if [[ "$(uname -s)" == Linux && "$(uname -m)" == "$target_cpu" ]]; then
  output="$("./${BINARY}")"
  if [[ "$output" != "Hello, World!" ]]; then
    echo "unexpected fission consumer output: $output" >&2
    exit 1
  fi
fi
