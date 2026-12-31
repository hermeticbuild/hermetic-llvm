#!/usr/bin/env bash
set -euo pipefail

tar -xf "$1" -C "$TEST_TMPDIR"
cd "$TEST_TMPDIR/bin"

for link in one two; do
  if [[ -L "$link" || ! "$link" -ef tool ]]; then
    echo "bin/$link is not a hard link to bin/tool" >&2
    exit 1
  fi
done

if [[ "$(readlink symlink)" != tool ]]; then
  echo "bin/symlink is not a symlink to tool" >&2
  exit 1
fi
