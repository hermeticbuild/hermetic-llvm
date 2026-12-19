#!/usr/bin/env bash
# Run from the directory containing both distributions and the test APEs.
set -euxo pipefail

zstd -dc cosmo.tar.zst | tar -xf -
zstd -d llvm_distribution.tar.zst
# Extract llvm.com and its resource headers without requiring symlink
# creation privileges on Windows.
tar -xf llvm_distribution.tar --exclude bin
tar -xf llvm_distribution.tar bin/llvm.com
mv bin/zipobj bin/zipobj.com
mv bin/pecheck bin/pecheck.com
# actions/download-artifact creates files with mode 0644.
programs=(smoke_source.com mutex_handoff.com mutex_handoff_published.com)
chmod +x "${programs[@]}"

export TMPDIR="$PWD/"

run_ape() {
    case "$OSTYPE" in
        msys*|cygwin*) "$@" ;;
        *) /bin/sh "$@" ;;
    esac
}

run_ape bin/pecheck.com bin/llvm.com "${programs[@]}"
for program in "${programs[@]}"; do
    run_ape "./$program"
done
cat >size.c <<'EOF'
#include <stddef.h>
int width(void) { return sizeof(size_t); }
int main(void) { return width() != sizeof(void *); }
EOF
cat >bits.c <<'EOF'
int width(void);
int bits(void) { return width() * 8; }
EOF
run_ape bin/llvm.com clang --target=wasm32-unknown-unknown -ffreestanding \
    -nostdlibinc -fno-integrated-cc1 -emit-llvm -c size.c bits.c
run_ape bin/llvm.com llvm-link size.bc bits.bc -o linked.bc
run_ape bin/llvm.com llvm-ar rcs size.a linked.bc
run_ape bin/llvm.com wasm-ld --no-entry --export=bits size.a -o size.wasm
node <<'EOF'
const wasm = new WebAssembly.Module(require('node:fs').readFileSync('size.wasm'))
require('node:assert').strictEqual(new WebAssembly.Instance(wasm).exports.bits(), 32)
EOF
run_ape bin/zipobj.com -a aarch64 -o asset.o smoke_source.com
run_ape bin/llvm.com llvm-readobj --sections asset.o | grep -Fw .zip.file
if [[ $OSTYPE == darwin* ]]; then
    arch=$(uname -m)
    sdk=$(xcrun --show-sdk-path)
    run_ape bin/llvm.com clang -target "$arch-apple-macos13" -isysroot "$sdk" -c size.c
    run_ape bin/llvm.com ld64.lld -arch "$arch" -platform_version macos 13.0 13.0 \
        -syslibroot "$sdk" -adhoc_codesign size.o -lSystem -o program
    ./program
    run_ape bin/llvm.com llvm-lipo -create program -output universal
    run_ape bin/llvm.com llvm-lipo -thin "$arch" universal -output thin
    ./thin
fi
if [[ $OSTYPE == darwin* && $(uname -m) == arm64 ]]; then
    for program in "${programs[@]}"; do
        bin/ape-x86_64.macho "./$program"
    done
    bin/ape-x86_64.macho bin/zipobj.com -a aarch64 -o rosetta.o smoke_source.com
    cmp asset.o rosetta.o
fi
