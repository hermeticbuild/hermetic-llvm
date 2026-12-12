#!/usr/bin/env bash
set -euo pipefail

fail() {
    echo >&2 "$@"
    exit 1
}

: "${FLAGS:?}" "${BASELINE_FLAGS:?}"
COMPILE_FLAG="${1:?expected compile flag required}"
LINK_FLAG="${2:?expected link flag required}"

expected=(
    "c-compile: ${COMPILE_FLAG}"
    "c++-compile: ${COMPILE_FLAG}"
    "c++-link-executable: ${LINK_FLAG}"
    "c++-link-dynamic-library: ${LINK_FLAG}"
)
for line in "${expected[@]}"; do
    grep -Fxq -- "${line}" "${FLAGS}" ||
        fail "treat_warnings_as_errors does not add \"${line}\":" "$(cat "${FLAGS}")"
    if grep -Fxq -- "${line}" "${BASELINE_FLAGS}"; then
        fail "\"${line}\" is present without treat_warnings_as_errors"
    fi
done
