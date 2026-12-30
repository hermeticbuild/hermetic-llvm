#!/usr/bin/env bash
# Check the archive's symbol definitions, member names and member order.
set -euo pipefail
export LC_ALL=C

readelf=$1
archive=$2

"$readelf" --wide --symbols "$archive" | awk '
  /^File: / {
    member = $0
    sub(/^.*\(/, "", member)
    sub(/(\.pic)?\.o\)$/, "", member)
  }
  member ~ /^lse_/ && $4 == "FUNC" && $5 == "GLOBAL" && $7 != "UND" {
    print member, $8
  }
' > "$TEST_TMPDIR/actual"

orders=(relax acq rel acq_rel sync)
for op in cas swp ldadd ldclr ldeor ldset; do
  for size in 1 2 4 8 16; do
    if [[ "$size" == 16 && "$op" != cas ]]; then
      continue
    fi
    for i in "${!orders[@]}"; do
      printf 'lse_%s_%d_%d __aarch64_%s%d_%s\n' \
        "$op" "$size" "$((i + 1))" "$op" "$size" "${orders[i]}"
    done
  done
done > "$TEST_TMPDIR/expected"

diff -u "$TEST_TMPDIR/expected" "$TEST_TMPDIR/actual"
