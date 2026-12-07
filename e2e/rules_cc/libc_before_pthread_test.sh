#!/usr/bin/env bash
set -euo pipefail

assert_needed() {
  local so="$1"
  local lib="$2"
  local out
  out="$("${READELF}" --dynamic "${so}")"
  if ! grep -Fq "Shared library: [${lib}]" <<<"${out}"; then
    echo "FAIL: ${so} missing DT_NEEDED ${lib}" >&2
    echo "${out}" >&2
    exit 1
  fi
}

assert_not_needed() {
  local so="$1"
  local lib="$2"
  local out
  out="$("${READELF}" --dynamic "${so}")"
  if grep -Fq "Shared library: [${lib}]" <<<"${out}"; then
    echo "FAIL: ${so} unexpectedly has DT_NEEDED ${lib}" >&2
    echo "${out}" >&2
    exit 1
  fi
}

assert_dynsym() {
  local so="$1"
  local sym="$2"
  local out
  out="$("${READELF}" --dyn-syms --wide "${so}")"
  if ! grep -Eq "UND[[:space:]]+${sym}([[:space:]]|$)" <<<"${out}"; then
    echo "FAIL: ${so} missing undefined dynamic symbol ${sym}" >&2
    echo "${out}" >&2
    exit 1
  fi
}

# C-only .so drops libpthread.so.0 on every glibc version; opt-out restores it.
assert_needed "${C_ONLY}" "libc.so.6"
assert_not_needed "${C_ONLY}" "libpthread.so.0"
assert_dynsym "${C_ONLY}" "open@GLIBC_2\.2\.5"
assert_dynsym "${C_ONLY}" "close@GLIBC_2\.2\.5"

assert_needed "${C_ONLY_OPTOUT}" "libpthread.so.0"

case "${GLIBC_VERSION}" in
  2.17)
    assert_needed "${PTHREAD}" "libc.so.6"
    assert_needed "${PTHREAD}" "libpthread.so.0"
    assert_needed "${PTHREAD}" "libdl.so.2"
    assert_dynsym "${PTHREAD}" "pthread_create@GLIBC_2\.2\.5"
    assert_dynsym "${PTHREAD}" "dlopen@GLIBC_2\.2\.5"
    ;;
  2.34)
    assert_needed "${PTHREAD}" "libc.so.6"
    assert_not_needed "${PTHREAD}" "libpthread.so.0"
    assert_not_needed "${PTHREAD}" "libdl.so.2"
    assert_dynsym "${PTHREAD}" "pthread_create@GLIBC_2\.34"
    assert_dynsym "${PTHREAD}" "dlopen@GLIBC_2\.34"

    assert_needed "${PTHREAD_OPTOUT}" "libpthread.so.0"
    assert_needed "${PTHREAD_OPTOUT}" "libdl.so.2"
    assert_dynsym "${PTHREAD_OPTOUT}" "pthread_create@GLIBC_2\.2\.5"
    assert_dynsym "${PTHREAD_OPTOUT}" "dlopen@GLIBC_2\.2\.5"
    ;;
  *)
    echo "FAIL: unsupported GLIBC_VERSION=${GLIBC_VERSION}" >&2
    exit 1
    ;;
esac
