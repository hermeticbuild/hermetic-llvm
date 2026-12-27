# Maintaining LLVM source patches

Each supported LLVM major owns a complete set of patches in `<major>.x/patches/`.
Keep a separate copy for each major that needs a fix, even when the files are
identical. Use the same filename for the same fix across majors where possible.

When adding or changing a patch, check **every supported LLVM major**. Does the
problem affect that release? Does its source archive already contain the fix?
A merge to LLVM main alone does not answer either question. Update each
affected major independently, including any copies that need adaptation.

List filenames in application order in `extensions/llvm.bzl`. Record the
upstream PR or commit, its status and any local changes alongside each entry.
If a fix shipped partway through a release line, keep the patch for earlier
releases and gate it in `_default_source_patches`. For example, LLVM 23.1.3
includes the arm64e.x1 fix, so 23.1.2 needs that patch and 23.1.3 skips it.
