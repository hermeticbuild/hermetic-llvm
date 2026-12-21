#!/usr/bin/env bash
set -euo pipefail

bin="$PWD/${1%/*}"
cd "$TEST_TMPDIR"

# The host stub needs a declaration only. No ROCm SDK or GPU is required.
cat > kernel.hip <<'HIP'
extern "C" int hipLaunchKernel(const void *, unsigned, unsigned, void **, unsigned long, void *);
extern "C" __attribute__((global)) void kernel() {}
HIP

# Require Clang and its subprocesses to find every helper beside the driver.
export PATH=/nonexistent
"$bin/clang++" -no-canonical-prefixes --target=x86_64-unknown-linux-gnu \
  -nogpuinc -nogpulib -nostdinc --offload-new-driver --offload-arch=gfx942 \
  -c kernel.hip -o kernel.o
"$bin/llvm-objcopy" --dump-section=.hip_fatbin=kernel.hipfb kernel.o
targets=$("$bin/clang-offload-bundler" -type=o -input=kernel.hipfb -list)
if [[ "$targets" != *"amdgcn-amd-amdhsa--gfx942"* ]]; then
  echo "Missing gfx942 image in HIP bundle: $targets" >&2
  exit 1
fi
