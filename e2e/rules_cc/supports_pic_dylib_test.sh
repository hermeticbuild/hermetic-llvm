#!/usr/bin/env bash
set -euo pipefail

if [[ ! -e "$BIN" ]]; then
  echo "supports_pic dylib test: binary not found: $BIN"
  exit 1
fi

case "$BIN" in
  *.dylib)
    echo "supports_pic dylib test: detected dylib output: $BIN"
    ;;
  *)
    echo "supports_pic dylib test: expected .dylib output, got: $BIN"
    exit 1
    ;;
esac
