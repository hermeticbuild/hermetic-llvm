#!/usr/bin/env bash
set -euo pipefail

symbols="$("$1" -n -j "$2")"
actual=()
while IFS= read -r symbol; do
    case "${symbol#_}" in
        first|second|twice) actual+=("${symbol#_}") ;;
    esac
done <<< "$symbols"
IFS=,
echo "Symbol order: ${actual[*]}"
[[ "${actual[*]}" == "$3" ]]
