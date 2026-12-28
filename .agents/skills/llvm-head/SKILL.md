---
name: llvm-head
description: Build hermetic-llvm's Stage 1 driver from upstream LLVM HEAD, diagnose compatibility failures and propose small fixes that preserve supported LLVM releases.
---

# Check LLVM HEAD

Use [Working at LLVM HEAD](../../../docs/llvm-head.md) for the commands
and last verified revision pair.

1. Fetch hermetic-llvm main and work in a disposable checkout of that commit.
   Resolve `llvm/llvm-project` main once unless a commit was requested. Record
   both SHAs, the numeric LLVM version and the archive digest.
2. Select `llvm.from_archive` with `default_patches = True` in the scratch
   root module. Reuse the same archive with `--distdir` throughout. Build
   `//toolchain/bootstrap/stage1:llvm` with `--config=remote` for macOS arm64
   and Linux x86_64. Run or save each driver before switching platforms.
   A released Stage 0 seed is expected for an unreleased LLVM version.
3. Exercise the driver checks on matching hosts. Distinguish built targets
   from executed tests. If both builds and available checks pass, report
   the revisions, results and any coverage gaps. Stop there.

## When a build breaks

- Capture the first failing action. Separate infrastructure failures from
  source changes. Compare the affected files with the documented good LLVM
  commit and check for an existing fix before making changes.
- Inspect the assembled Bazel package. Its upstream BUILD files come from
  `utils/bazel/llvm-project-overlay`. For a new major, check
  `_LLVM_PATCHES_BY_MAJOR` in `extensions/llvm.bzl` since a missing key
  selects no patches. Follow the [patch policy](../../../3rd_party/llvm-project/README.d).
- Reproduce the smallest failure and propose a focused fix. Verify it by
  rebuilding the Stage 1 drivers from the same archive with the default
  patches. Keep scratch source overrides and reduced tool lists out of the fix.
- Check the default version in `MODULE.bazel` and the other supported majors
  listed under `llvm_version_analysis` in `.github/workflows/ci.yaml` without
  source overrides. Compare Stage 1 analysis with `--nobuild` before and after.
  Exercise affected consumers, including the in-tree Linux runtimes for
  libc++ changes. A macOS build can use SDK headers instead.

Report the first failure, cause, proposed change and verification. Keep
proposals local unless asked to publish them. Refresh the documented pin
alongside a verified compatibility fix. Leave it intact on failure.
