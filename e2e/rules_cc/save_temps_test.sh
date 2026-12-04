#!/usr/bin/env bash
set -euo pipefail

fail() {
    echo >&2 "$@"
    exit 1
}

found_preprocessed=no
found_assembly=no
for output in ${SAVE_TEMPS_OUTPUTS}; do
    [[ -s "${output}" ]] || fail "missing or empty --save_temps output: ${output}"
    case "${output}" in
        *.i | *.ii)
            # An object file written under the preprocessed name would contain
            # neither the expanded macro nor the source text.
            grep -Fq "return 42;" "${output}" ||
                fail "not a preprocessed source: ${output}"
            if grep -Fq "SAVE_TEMPS_ANSWER" "${output}"; then
                fail "macro not expanded in preprocessed source: ${output}"
            fi
            found_preprocessed=yes
            ;;
        *.s)
            grep -Fq "save_temps_answer:" "${output}" ||
                fail "not an assembly listing: ${output}"
            found_assembly=yes
            ;;
    esac
done

[[ "${found_preprocessed}" == yes ]] ||
    fail "no preprocessed source among: ${SAVE_TEMPS_OUTPUTS}"
[[ "${found_assembly}" == yes ]] ||
    fail "no assembly listing among: ${SAVE_TEMPS_OUTPUTS}"
