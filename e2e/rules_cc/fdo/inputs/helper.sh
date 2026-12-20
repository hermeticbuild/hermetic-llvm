#!/usr/bin/env bash
# This input belongs to the helper alone.
set -eu
grep -qx ready "$0.runfiles/_main/fdo/inputs/helper input.txt"
