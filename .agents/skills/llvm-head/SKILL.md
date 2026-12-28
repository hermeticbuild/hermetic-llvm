---
name: llvm-head
description: Triage the weekly Verify LLVM HEAD workflow in hermetic-llvm, reproduce a specific LLVM commit and propose compatibility fixes that preserve supported releases.
---

# Check LLVM HEAD

Use [Working at LLVM HEAD](../../../docs/llvm-head.md) for the source overrides,
driver checks and manual workflow. Keep the GitHub run as the record of what
was built.

## Select the run

For a weekly check, find the latest scheduled run on the default branch.
An explicit run URL or LLVM revision takes precedence for a manual investigation.

```sh
gh run list -R hermeticbuild/hermetic-llvm -w llvm-head.yml --event schedule \
  --branch main --limit 1 --json databaseId,attempt,headSha,createdAt,status,conclusion,url
```

- Check the date against this week's Monday 04:17 UTC schedule. If this week's
  run is missing, queued or still building, report that state and its link if
  available. Don't substitute a manual run, last week's result or a local build.
- `headSha` identifies **hermetic-llvm**. Get the **LLVM** commit from the same
  attempt's summary or build log. The line `LLVM <version> at <commit>, SHA256
  <digest>` identifies the archive. If the download failed, look for the
  build step's `LLVM_COMMIT` or the run link in the weekly issue.
- On success, report the two revisions and link to the run and its
  `llvm-head-<commit>` artifact if available. Stop there. A successful package build
  does not establish that the binaries ran on every host.
- For a failed run, inspect the first failing step and its log. Separate
  checkout, archive resolution, executor, quota and upload errors from
  compilation failures. If the LLVM pin is unavailable, report the missing
  evidence. Never guess it from today's upstream branch.

```sh
gh run view "$run" -R hermeticbuild/hermetic-llvm --attempt "$attempt" --log
```

## Investigate a compatibility failure

1. Check for an existing fix. Compare the failing files with the previous
   successful run on both repositories. Use the documented Stage 1 example
   only as a fallback for Stage 1 failures.
2. Start from the run's hermetic-llvm SHA in an isolated checkout. Reuse its
   exact LLVM archive and check the digest before building. Use the remote
   executor when configured. Reproduce the smallest failing action with the
   original platform, bootstrap stage and flags before changing anything.
3. Identify the upstream change. Inspect the merged Bazel package and its
   inputs, including `utils/bazel/llvm-project-overlay`. For a new LLVM major
   check `_LLVM_PATCHES_BY_MAJOR` in `extensions/llvm.bzl` since a missing key
   selects no patches. Follow [the patch policy](../../../3rd_party/llvm-project/README.d).
4. Prepare the smallest fix on current main, checking whether main already
   fixes the same LLVM pin. Keep temporary source overrides out of the diff.
   Repeat the failing action with the default patches, then exercise the
   affected driver or runtime. A Stage 1 build alone cannot verify a failure
   in profile training, Stage 3 linking or packaging.
5. Check the default release in `MODULE.bazel` and the other releases in
   `llvm_version_analysis` in `.github/workflows/ci.yaml` without source
   overrides. Start with analysis of `//toolchain/bootstrap/stage1:llvm`
   using `bazel build --config=remote --nobuild`.
   For libc++ changes exercise the in-tree Linux runtimes, since a macOS
   build can use the SDK headers.

Report the run, exact revisions, first failure, reproduction, proposed change,
verification and gaps. Leave proposals local unless asked to publish them.
The workflow owns weekly failure notifications. Avoid opening a second issue.
Refresh the documented example alongside verified compatibility changes.
A green Monday only needs a report.
