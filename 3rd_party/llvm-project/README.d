# Maintaining LLVM source patches

Each supported LLVM major owns a complete set of patches in `<major>.x/patches/`.
Keep a separate copy for each major that needs a fix, even when the files are
identical. Use the same filename for the same fix across majors where possible.

When adding or changing a patch, check **every supported LLVM major**. Does the
problem affect that release? Does its source archive already contain the fix?
A merge to LLVM main alone does not answer either question. Update each
affected major independently, including any copies that need adaptation.

List filenames in application order in `extensions/llvm.bzl`. Put one short
comment above each entry. Qualify every upstream PR as
`llvm/llvm-project#<number>`, including each PR in a list.

    # Merged llvm/llvm-project#222721. Included since LLVM 23.1.3.
    # Merged llvm/llvm-project#189475 + local changes.
    # Open llvm/llvm-project#177868 + local changes.
    # Local revert of llvm/llvm-project#169405.
    # Local.

Use the first verified LLVM release containing the fix. If only the merge
date is known, use `# Merged llvm/llvm-project#234322 on 2026-10-22.`
Use `# Open llvm/llvm-project#178425.` for a pending PR. Add `+ local changes`
when the patch includes behavior outside the cited PRs. Context adjustments
for a backport do not count.

Keep the patch for earlier releases that still need it. Gate its use in
`_default_source_patches`, as for arm64e.x1 before LLVM 23.1.3.
