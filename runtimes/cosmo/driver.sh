#!/bin/sh
set -eu

# Clang calls this script as its linker. Invoke the matching released GNU BFD
# through the APE loader so the action works without binfmt_misc.
if [ "${COSMO_INVOKE_BFD:-}" ]; then
    exec "$COSMO_APE_LOADER" "$COSMO_BFD" "$@"
fi

compile_with_tlscc() (
    asm=$COSMO_OUTPUT.tls.s
    trap 'rm -f "$asm"' EXIT

    # tlscc matches complete instructions in Clang's assembly listing.
    if [ "$COSMO_TLS_CPU" = x86_64 ]; then
        set -- "$@" -mllvm -x86-asm-syntax=att
    fi
    # Keep Bazel's -o so Clang computes the original depfile target and .dwo name.
    "$COSMO_CLANG" "$@" -Qunused-arguments -S -fno-verbose-asm "$COSMO_SOURCE"
    "$COSMO_APE_LOADER" "$COSMO_TLSCC" -a "$COSMO_TLS_CPU" < "$COSMO_OUTPUT" > "$asm"
    if [ "${COSMO_SAVE_TEMPS:-}" = assembly ]; then
        mv "$asm" "$COSMO_OUTPUT"
    else
        # Clang already emitted DWARF. Omit line tables for the temporary .s.
        "$COSMO_CLANG" "$@" -Qunused-arguments -g0 -x assembler -c "$asm"
    fi
)

if [ "${COSMO_INTRINSICS:-}" ]; then
    set -- -isystem "$COSMO_INTRINSICS" "$@"
fi

if [ "${COSMO_BFD:-}" ]; then
    COSMO_INVOKE_BFD=1 "$COSMO_CLANG" "--ld-path=$0" "$@" ${COSMO_LIBCXX:+-lcxx} -lcosmo
elif [ "$COSMO_TLSCC" != - ] && [ "${COSMO_TLS_CPU:-}" ] && [ "${COSMO_SAVE_TEMPS:-}" != preprocess ]; then
    compile_with_tlscc "$@"
else
    "$COSMO_CLANG" "$@" ${COSMO_SOURCE:+"$COSMO_SOURCE"}
fi

if [ "${COSMO_OUTPUT:-}" ] && [ "$COSMO_FIXUPOBJ" != - ] && [ -z "${COSMO_SAVE_TEMPS:-}" ]; then
    exec "$COSMO_APE_LOADER" "$COSMO_FIXUPOBJ" "$COSMO_OUTPUT"
fi
