#!/bin/sh
set -eu

readelf=$1
case $2 in
    aarch64) call='R_AARCH64_CALL26[[:space:]].* __get_tls_x' ;;
    x86_64) call='R_X86_64_(PLT|PC)32[[:space:]].* __(get|add)_tls_r' ;;
    *) exit 2 ;;
esac
shift 2
if [ "$#" -ne 2 ]; then
    echo "Expected the C and C++ smoke objects, got $#" >&2
    exit 1
fi
for obj do
    relocs=$("$readelf" --relocs --wide "$obj")
    if ! printf '%s\n' "$relocs" | grep -Eq "$call"; then
        printf '%s has no call to a Cosmopolitan TLS accessor\n%s\n' "$obj" "$relocs" >&2
        exit 1
    fi
done
