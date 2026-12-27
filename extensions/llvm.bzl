load("@bazel_skylib//lib:structs.bzl", "structs")
load("//private:llvm_project_archive.bzl", "llvm_project_archive")
load("//private:llvm_project_common.bzl", "default_source_excludes")
load("//private:llvm_project_from_git.bzl", "llvm_project_from_git")
load("//private:llvm_project_from_path.bzl", "llvm_project_from_path")

_DEFAULT_LLVM_VERSIONS_INDEX_FILE = "//:llvm_versions.json"

# The lists below determine which releases use each patch. Keep labels stable
# because llvm.from_archive callers can name them in exclude_default_patches.
# Version notes cover supported releases.
#
# PR numbers refer to llvm/llvm-project as of 2026-12-27. Backports can differ
# from upstream. Local means we found no matching LLVM PR for that change.

# LLVM 23 with Flang. Merged in llvm/llvm-project#233251.
_FLANG_23_SOURCE_PATCH = "//3rd_party/llvm-project/23.x/patches:flang-rtbuilder-windows-gnu.patch"

_LLVM_21_SOURCE_PATCHES = [
    # Open PR llvm/llvm-project#203321.
    "//3rd_party/llvm-project/21.x/patches:lld-coff-thinlto-lazy-index.patch",
    # Independent fix. Open PR #234375 addresses the same weak alias ownership bug.
    "//3rd_party/llvm-project/21.x/patches:lld-coff-lto-weak-alias-prevailing.patch",
    # Open PR llvm/llvm-project#178425.
    "//3rd_party/llvm-project/21.x/patches:llvm-link-multicall.patch",
    # Merged PRs #149584 and #158365 cover rule loads. Disabling clang-fuzzer protos is local.
    "//3rd_party/llvm-project/21.x/patches:llvm-bazel9.patch",
    # Merged PR #171761 covers linking and file generation. The BLAKE3 assembly change is local.
    "//3rd_party/llvm-project/21.x/patches:windows_link_and_genrule.patch",
    # Local. Use a C++ resource bundler to avoid a Python dependency.
    "//3rd_party/llvm-project/21.x/patches:bundle_resources_no_python.patch",
    # Merged in llvm/llvm-project#152752.
    "//3rd_party/llvm-project/21.x/patches:no_zlib_genrule.patch",
    # Local. Remove unused Python targets from the bootstrap build.
    "//3rd_party/llvm-project/21.x/patches:no_rules_python.patch",
    # Merged in llvm/llvm-project#182998.
    "//3rd_party/llvm-project/21.x/patches:llvm-windows-stack-size.patch",
    # Local Bazel setting. Merged PR #239750 removed CLANG_BUILD_STATIC upstream.
    "//3rd_party/llvm-project/21.x/patches:clang-bazel-static-windows.patch",
    # Merged in PRs #156547 and #157610.
    "//3rd_party/llvm-project/21.x/patches:libcxx-lgamma_r.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#217694.
    "//3rd_party/llvm-project/x.x/patches:libcxx-vcruntime-nothrow.patch",
    # Merged in PRs #171761 and #217695.
    "//3rd_party/llvm-project/21.x/patches:llvm-bazel-blake3-windows-gnu.patch",
    # Merged in llvm/llvm-project#217557.
    "//3rd_party/llvm-project/21.x/patches:llvm-bazel-windows-arm64-config.patch",
    # Adapted from merged PRs #169146 and #169450.
    "//3rd_party/llvm-project/21.x/patches:llvm-compression-defines.patch",
    # Merged in llvm/llvm-project#187023.
    "//3rd_party/llvm-project/before23.x/patches:llvm-loop-invariant-dependence.patch",
    # Merged PRs #67757 and #207295 cover headers and musl. The TableGen change is local.
    "//3rd_party/llvm-project/before23.x/patches:llvm-extra.patch",
    # Merged in llvm/llvm-project#181582.
    "//3rd_party/llvm-project/before23.x/patches:llvm-bzl-library.patch",
    # Open PR llvm/llvm-project#178294.
    "//3rd_party/llvm-project/before23.x/patches:llvm-cov-multicall.patch",
    # Merged in llvm/llvm-project#194763.
    "//3rd_party/llvm-project/before23.x/patches:llvm-readtapi-multicall.patch",
    # Merged in llvm/llvm-project#189495.
    "//3rd_party/llvm-project/before23.x/patches:llvm-install-name-tool-output.patch",
    # Merged in llvm/llvm-project#205846.
    "//3rd_party/llvm-project/before23.x/patches:llvm-driver-tool-order.patch",
    # Merged in llvm/llvm-project#177394.
    "//3rd_party/llvm-project/before23.x/patches:llvm-dsymutil-corefoundation.patch",
    # Merged in llvm/llvm-project#177042.
    "//3rd_party/llvm-project/before23.x/patches:pfm-rules-cc-load.patch",
    # Merged in llvm/llvm-project#189475.
    "//3rd_party/llvm-project/before23.x/patches:clang-hardlink-filenames.patch",
    # Local. Reparse optimized ThinLTO bitcode in a fresh context before code generation.
    "//3rd_party/llvm-project/before23.x/patches:thinlto-roundtrip-before-codegen.patch",
    # Merged in llvm/llvm-project#203739.
    "//3rd_party/llvm-project/before23.x/patches:llvm-abi-breaking-checks.patch",
    # LLVM 21–23. Local. Use mimalloc for the Linux and macOS multicall binary.
    "//3rd_party/llvm-project/x.x/patches:llvm-mimalloc.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#223989.
    "//3rd_party/llvm-project/x.x/patches:llvm-musl-stack-size.patch",
    # LLVM 21–23. Open PR #182202. See also merged PR #249113 for reinvocation.
    "//3rd_party/llvm-project/x.x/patches:clang-prepend-arg-reexec.patch",
    # LLVM 21–23. Local. Package builtin headers separately from frontend runfiles.
    "//3rd_party/llvm-project/x.x/patches:no_frontend_builtin_headers.patch",
    # LLVM 21–23. Local. Rank matches at runtime. Merged PR #180607 only sorts the Bazel tool list.
    "//3rd_party/llvm-project/x.x/patches:llvm-driver-best-tool-match.patch",
    # LLVM 21–23. Local. Allow the internal symbolizer to omit its __cxa_atexit override.
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-symbolizer_skip_cxa_atexit.patch",
    # LLVM 21–23. Local. Keep lit labels loadable without rules_python.
    "//3rd_party/llvm-project/x.x/patches:lit_test_stub.patch",
    # LLVM 21–23. Open PR llvm/llvm-project#203365.
    "//3rd_party/llvm-project/x.x/patches:lld-macho-thinlto-obj-path.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#234322.
    "//3rd_party/llvm-project/x.x/patches:thinlto-deterministic-index-value-ids.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#218051.
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-msvc-trapping-math.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#240594.
    "//3rd_party/llvm-project/x.x/patches:clang-modules-codegen-exclude-from-explicit-instantiation.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#251337.
    "//3rd_party/llvm-project/x.x/patches:llvm-enable-threads-flag.patch",
]

_LLVM_22_SOURCE_PATCHES = [
    # LLVM 22 and LLVM 23 before 23.1.3. Merged in llvm/llvm-project#222721.
    "//3rd_party/llvm-project/x.x/patches:llvm-macho-arm64e-x1.patch",
    # LLVM 22 and 23. Open PR llvm/llvm-project#203321.
    "//3rd_party/llvm-project/22.x/patches:lld-coff-thinlto-lazy-index.patch",
    # Independent fix. Open PR #234375 addresses the same weak alias ownership bug.
    "//3rd_party/llvm-project/22.x/patches:lld-coff-lto-weak-alias-prevailing.patch",
    # Open PR llvm/llvm-project#178425.
    "//3rd_party/llvm-project/22.x/patches:llvm-link-multicall.patch",
    # Open PR #177868 covers option parsing. Bazel registration is local.
    "//3rd_party/llvm-project/22.x/patches:llvm-profdata-multicall.patch",
    # Open PR llvm/llvm-project#201730.
    "//3rd_party/llvm-project/22.x/patches:clang-format-multicall.patch",
    # Open PR llvm/llvm-project#201743.
    "//3rd_party/llvm-project/22.x/patches:clang-tidy-multicall.patch",
    # Open PRs #75867 and #76767 cover CLI changes. Multicall registration is local.
    "//3rd_party/llvm-project/22.x/patches:clangd-multicall.patch",
    # Merged PR #171761 covers linking and file generation. The BLAKE3 assembly change is local.
    "//3rd_party/llvm-project/22.x/patches:windows_link_and_genrule.patch",
    # LLVM 22 and 23. Local C++ resource bundler to avoid a Python dependency.
    "//3rd_party/llvm-project/22.x/patches:bundle_resources_no_python.patch",
    # Local. Remove unused Python targets from the bootstrap build.
    "//3rd_party/llvm-project/22.x/patches:no_rules_python.patch",
    # Merged in llvm/llvm-project#182998.
    "//3rd_party/llvm-project/22.x/patches:llvm-windows-stack-size.patch",
    # Local Bazel setting. Merged PR #239750 removed CLANG_BUILD_STATIC upstream.
    "//3rd_party/llvm-project/22.x/patches:clang-bazel-static-windows.patch",
    # Merged in PRs #156547 and #157610.
    "//3rd_party/llvm-project/22.x/patches:libcxx-lgamma_r.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#217694.
    "//3rd_party/llvm-project/x.x/patches:libcxx-vcruntime-nothrow.patch",
    # Merged in PRs #171761 and #217695.
    "//3rd_party/llvm-project/22.x/patches:llvm-bazel-blake3-windows-gnu.patch",
    # Merged in llvm/llvm-project#217557.
    "//3rd_party/llvm-project/22.x/patches:llvm-bazel-windows-arm64-config.patch",
    # LLVM 22 and 23. Open PR #224917. Merged PR #225158 adds a different wrapper upstream.
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-libxml2.patch",
    # Merged in llvm/llvm-project#187023.
    "//3rd_party/llvm-project/before23.x/patches:llvm-loop-invariant-dependence.patch",
    # Merged PRs #67757 and #207295 cover headers and musl. The TableGen change is local.
    "//3rd_party/llvm-project/before23.x/patches:llvm-extra.patch",
    # Merged in llvm/llvm-project#181582.
    "//3rd_party/llvm-project/before23.x/patches:llvm-bzl-library.patch",
    # Open PR llvm/llvm-project#178294.
    "//3rd_party/llvm-project/before23.x/patches:llvm-cov-multicall.patch",
    # Merged in llvm/llvm-project#194763.
    "//3rd_party/llvm-project/before23.x/patches:llvm-readtapi-multicall.patch",
    # Merged in llvm/llvm-project#189495.
    "//3rd_party/llvm-project/before23.x/patches:llvm-install-name-tool-output.patch",
    # Merged in llvm/llvm-project#205846.
    "//3rd_party/llvm-project/before23.x/patches:llvm-driver-tool-order.patch",
    # Merged in llvm/llvm-project#177394.
    "//3rd_party/llvm-project/before23.x/patches:llvm-dsymutil-corefoundation.patch",
    # Merged in llvm/llvm-project#177042.
    "//3rd_party/llvm-project/before23.x/patches:pfm-rules-cc-load.patch",
    # Merged in llvm/llvm-project#189475.
    "//3rd_party/llvm-project/before23.x/patches:clang-hardlink-filenames.patch",
    # Local. Reparse optimized ThinLTO bitcode in a fresh context before code generation.
    "//3rd_party/llvm-project/before23.x/patches:thinlto-roundtrip-before-codegen.patch",
    # Merged in llvm/llvm-project#203739.
    "//3rd_party/llvm-project/before23.x/patches:llvm-abi-breaking-checks.patch",
    # LLVM 21–23. Local. Use mimalloc for the Linux and macOS multicall binary.
    "//3rd_party/llvm-project/x.x/patches:llvm-mimalloc.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#223989.
    "//3rd_party/llvm-project/x.x/patches:llvm-musl-stack-size.patch",
    # LLVM 21–23. Open PR #182202. See also merged PR #249113 for reinvocation.
    "//3rd_party/llvm-project/x.x/patches:clang-prepend-arg-reexec.patch",
    # LLVM 21–23. Local. Package builtin headers separately from frontend runfiles.
    "//3rd_party/llvm-project/x.x/patches:no_frontend_builtin_headers.patch",
    # LLVM 21–23. Local. Rank matches at runtime. Merged PR #180607 only sorts the Bazel tool list.
    "//3rd_party/llvm-project/x.x/patches:llvm-driver-best-tool-match.patch",
    # LLVM 21–23. Local. Allow the internal symbolizer to omit its __cxa_atexit override.
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-symbolizer_skip_cxa_atexit.patch",
    # LLVM 21–23. Local. Keep lit labels loadable without rules_python.
    "//3rd_party/llvm-project/x.x/patches:lit_test_stub.patch",
    # LLVM 21–23. Open PR llvm/llvm-project#203365.
    "//3rd_party/llvm-project/x.x/patches:lld-macho-thinlto-obj-path.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#234322.
    "//3rd_party/llvm-project/x.x/patches:thinlto-deterministic-index-value-ids.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#218051.
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-msvc-trapping-math.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#240594.
    "//3rd_party/llvm-project/x.x/patches:clang-modules-codegen-exclude-from-explicit-instantiation.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#251337.
    "//3rd_party/llvm-project/x.x/patches:llvm-enable-threads-flag.patch",
]

# Among supported releases, only LLVM 23 uses these x.x files unless noted.
_LLVM_23_SOURCE_PATCHES = [
    # Open PR #254502. We take only the Support changes.
    "//3rd_party/llvm-project/23.x/patches:llvm-support-private-headers.patch",
    # Merged in llvm/llvm-project#226911.
    "//3rd_party/llvm-project/23.x/patches:llvm-macho-thinlto-guid.patch",
    # Merged in llvm/llvm-project#242742.
    "//3rd_party/llvm-project/23.x/patches:dwarflinker-inlined-function-statics.patch",
    # Merged in llvm/llvm-project#240432.
    "//3rd_party/llvm-project/23.x/patches:dwarflinker-str-offsets-recloned-unit.patch",
    # Merged in llvm/llvm-project#220109.
    "//3rd_party/llvm-project/23.x/patches:acceltable-colliding-hash-order.patch",
    # LLVM 22 and LLVM 23 before 23.1.3. Merged in llvm/llvm-project#222721.
    "//3rd_party/llvm-project/x.x/patches:llvm-macho-arm64e-x1.patch",
    # Local Bazel setting. Merged PR #239750 removed CLANG_BUILD_STATIC upstream.
    "//3rd_party/llvm-project/x.x/patches:clang-bazel-static-windows.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#217694.
    "//3rd_party/llvm-project/x.x/patches:libcxx-vcruntime-nothrow.patch",
    # LLVM 22 and 23. Open PR llvm/llvm-project#203321.
    "//3rd_party/llvm-project/22.x/patches:lld-coff-thinlto-lazy-index.patch",
    # Independent fix. Open PR #234375 addresses the same weak alias ownership bug.
    "//3rd_party/llvm-project/23.x/patches:lld-coff-lto-weak-alias-prevailing.patch",
    # Merged in llvm/llvm-project#215299.
    "//3rd_party/llvm-project/x.x/patches:llvm-http-windows-gnu.patch",
    # Merged in llvm/llvm-project#217695.
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-blake3-windows-clang-cl.patch",
    # Merged in llvm/llvm-project#217557.
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-windows-arm64-config.patch",
    # Open PR llvm/llvm-project#178425.
    "//3rd_party/llvm-project/x.x/patches:llvm-link-multicall.patch",
    # Open PR #177868 covers option parsing. Bazel registration is local.
    "//3rd_party/llvm-project/x.x/patches:llvm-profdata-multicall.patch",
    # Open PR llvm/llvm-project#201730.
    "//3rd_party/llvm-project/x.x/patches:clang-format-multicall.patch",
    # Open PR llvm/llvm-project#201743.
    "//3rd_party/llvm-project/x.x/patches:clang-tidy-multicall.patch",
    # Open PRs #75867 and #76767 cover CLI changes. Multicall registration is local.
    "//3rd_party/llvm-project/x.x/patches:clangd-multicall.patch",
    # LLVM 22 and 23. Local C++ resource bundler to avoid a Python dependency.
    "//3rd_party/llvm-project/22.x/patches:bundle_resources_no_python.patch",
    # Local. Remove unused Python targets from the bootstrap build.
    "//3rd_party/llvm-project/x.x/patches:no_rules_python.patch",
    # Merged in llvm/llvm-project#238034.
    "//3rd_party/llvm-project/23.x/patches:instrumentor-template.patch",
    # Local. Keep the host shell environment out of TableGen actions.
    "//3rd_party/llvm-project/x.x/patches:llvm-extra.patch",
    # Open PR llvm/llvm-project#178294.
    "//3rd_party/llvm-project/x.x/patches:llvm-cov-multicall.patch",
    # Local. Reparse optimized ThinLTO bitcode in a fresh context before code generation.
    "//3rd_party/llvm-project/x.x/patches:thinlto-roundtrip-before-codegen.patch",
    # LLVM 22 and 23. Open PR #224917. Merged PR #225158 adds a different wrapper upstream.
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-libxml2.patch",
    # LLVM 21–23. Local. Use mimalloc for the Linux and macOS multicall binary.
    "//3rd_party/llvm-project/x.x/patches:llvm-mimalloc.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#223989.
    "//3rd_party/llvm-project/x.x/patches:llvm-musl-stack-size.patch",
    # LLVM 21–23. Open PR #182202. See also merged PR #249113 for reinvocation.
    "//3rd_party/llvm-project/x.x/patches:clang-prepend-arg-reexec.patch",
    # LLVM 21–23. Local. Package builtin headers separately from frontend runfiles.
    "//3rd_party/llvm-project/x.x/patches:no_frontend_builtin_headers.patch",
    # LLVM 21–23. Local. Rank matches at runtime. Merged PR #180607 only sorts the Bazel tool list.
    "//3rd_party/llvm-project/x.x/patches:llvm-driver-best-tool-match.patch",
    # LLVM 21–23. Local. Allow the internal symbolizer to omit its __cxa_atexit override.
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-symbolizer_skip_cxa_atexit.patch",
    # LLVM 21–23. Local. Keep lit labels loadable without rules_python.
    "//3rd_party/llvm-project/x.x/patches:lit_test_stub.patch",
    # LLVM 21–23. Open PR llvm/llvm-project#203365.
    "//3rd_party/llvm-project/x.x/patches:lld-macho-thinlto-obj-path.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#234322.
    "//3rd_party/llvm-project/x.x/patches:thinlto-deterministic-index-value-ids.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#218051.
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-msvc-trapping-math.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#240594.
    "//3rd_party/llvm-project/x.x/patches:clang-modules-codegen-exclude-from-explicit-instantiation.patch",
    # LLVM 21–23. Merged in llvm/llvm-project#251337.
    "//3rd_party/llvm-project/x.x/patches:llvm-enable-threads-flag.patch",
]

# LLVM 23 with Flang. Merged PRs #243799 and #243800 cover runtime configuration.
# The source exports and visibility for @llvm//runtimes/flang are local.
_FLANG_RUNTIME_23_SOURCE_PATCH = "//3rd_party/llvm-project/23.x/patches:flang-runtime-build.patch"

_LLVM_PATCHES_BY_MAJOR = {
    21: _LLVM_21_SOURCE_PATCHES,
    22: _LLVM_22_SOURCE_PATCHES,
    23: _LLVM_23_SOURCE_PATCHES,
    # So that anyone can test with the next LLVM major easily.
    # LLVM 24 includes arm64e.x1 support, the instrumentor template rule, the
    # fix for homing functions excluded from explicit instantiation, the
    # dsymutil determinism fixes and GUID-ordered distributed ThinLTO indexes.
    24: [
        patch
        for patch in _LLVM_23_SOURCE_PATCHES
        if patch not in (
            "//3rd_party/llvm-project/x.x/patches:llvm-macho-arm64e-x1.patch",
            "//3rd_party/llvm-project/23.x/patches:instrumentor-template.patch",
            "//3rd_party/llvm-project/x.x/patches:clang-modules-codegen-exclude-from-explicit-instantiation.patch",
            "//3rd_party/llvm-project/23.x/patches:dwarflinker-inlined-function-statics.patch",
            "//3rd_party/llvm-project/23.x/patches:dwarflinker-str-offsets-recloned-unit.patch",
            "//3rd_party/llvm-project/23.x/patches:acceltable-colliding-hash-order.patch",
            "//3rd_party/llvm-project/x.x/patches:thinlto-deterministic-index-value-ids.patch",
        )
    ],
}

def _archive_override_attrs(tag, llvm_version, include_flang):
    attrs = structs.to_dict(tag)
    default_patches = attrs.pop("default_patches")
    exclude_default_patches = attrs.pop("exclude_default_patches")
    if not default_patches:
        if exclude_default_patches:
            fail("exclude_default_patches requires default_patches = True")
        return attrs

    # Validate against the Flang patches too, so that one exclusion list works
    # whether or not HERMETIC_LLVM_INCLUDE_FLANG is set.
    all_patches = [Label(patch) for patch in _default_source_patches(llvm_version, True)]
    for exclude in exclude_default_patches:
        if exclude not in all_patches:
            fail("{} is not one of LLVM {}'s default patches".format(exclude, llvm_version))
    patches = [
        patch
        for patch in [Label(patch) for patch in _default_source_patches(llvm_version, include_flang)]
        if patch not in exclude_default_patches
    ]
    for patch in attrs["patches"]:
        if patch in patches:
            fail("{} is one of LLVM {}'s default patches; remove it from patches or add it to exclude_default_patches".format(patch, llvm_version))
    attrs["default_patches"] = patches
    return attrs

def _create_llvm_project_repository(mctx, llvm_version, llvm_version_index, targets):
    had_override = False
    include_flang = mctx.getenv("HERMETIC_LLVM_INCLUDE_FLANG") == "1"

    for module in mctx.modules:
        for tag in module.tags.from_path:
            if had_override:
                fail("Only one LLVM source override is allowed")
            had_override = True
            llvm_project_from_path(name = "llvm-project", path = tag.path, targets = targets)

        for tag in module.tags.from_git:
            if had_override:
                fail("Only one LLVM source override is allowed")
            had_override = True
            llvm_project_from_git(name = "llvm-project", targets = targets, **structs.to_dict(tag))

        for tag in module.tags.from_archive:
            if had_override:
                fail("Only one LLVM source override is allowed")
            had_override = True
            llvm_project_archive(name = "llvm-project", targets = targets, **_archive_override_attrs(tag, llvm_version, include_flang))

    if not had_override:
        source_archive = _source_archive_for_version(llvm_version, llvm_version_index, include_flang)
        llvm_project_archive(name = "llvm-project", targets = targets, **structs.to_dict(source_archive))

def _parse_llvm_major(llvm_version):
    major = llvm_version.partition(".")[0]
    if not major.isdigit():
        fail("Invalid LLVM version '{}': expected numeric major version prefix".format(llvm_version))

    return int(major)

def _default_source_patches(llvm_version, include_flang):
    major = _parse_llvm_major(llvm_version)
    patches = _LLVM_PATCHES_BY_MAJOR.get(major, [])
    if major == 23:
        version_parts = llvm_version.split("-")[0].split(".")
        minor, patch = int(version_parts[1]), int(version_parts[2])

        # LLVM 23.1.3 and later include llvm/llvm-project#222721.
        if minor > 1 or (minor == 1 and patch >= 3):
            patches = [
                source_patch
                for source_patch in patches
                if source_patch != "//3rd_party/llvm-project/x.x/patches:llvm-macho-arm64e-x1.patch"
            ]
    if major == 23 and include_flang:
        patches = patches + [_FLANG_23_SOURCE_PATCH, _FLANG_RUNTIME_23_SOURCE_PATCH]

    return patches

def _source_archive_for_version(llvm_version, llvm_version_index, include_flang):
    source_info = llvm_version_index.get(llvm_version)
    if source_info == None:
        fail("LLVM version '{}' is missing from llvm version index.".format(llvm_version))

    if type(source_info) != "dict":
        fail("Invalid llvm version index entry for '{}': expected dict, got {}".format(llvm_version, type(source_info)))

    if source_info.get("url") == None or source_info.get("sha256") == None:
        fail("Invalid llvm version index entry for '{}': expected keys 'url' and 'sha256'".format(llvm_version))

    patches = _default_source_patches(llvm_version, include_flang)
    excludes = default_source_excludes()
    if include_flang:
        excludes = [exclude for exclude in excludes if exclude != "flang-rt"]
    else:
        excludes.append("flang")

    return struct(
        strip_prefix = source_info.get("strip_prefix", "llvm-project-{}.src".format(llvm_version)),
        url = source_info["url"],
        sha256 = source_info["sha256"],
        patch_args = ["-p1"],
        patches = patches,
        excludes = excludes,
    )

def _llvm_version_repository_impl(rctx):
    rctx.file("BUILD.bazel", """\
load("@bazel_lib//:bzl_library.bzl", "bzl_library")

bzl_library(
    name = "version",
    srcs = ["version.bzl"],
    visibility = ["//visibility:public"],
)
""")
    rctx.file(
        "version.bzl",
        "LLVM_VERSION = {}\nLLVM_VERSION_MAJOR = {}\n".format(
            repr(rctx.attr.llvm_version),
            repr(str(_parse_llvm_major(rctx.attr.llvm_version))),
        ),
    )
    return rctx.repo_metadata(reproducible = True)

_llvm_version_repository = repository_rule(
    implementation = _llvm_version_repository_impl,
    attrs = {
        "llvm_version": attr.string(mandatory = True),
    },
)

def _root_direct_deps(mctx):
    for module in mctx.modules:
        if module.is_root:
            return ["llvm-project", "llvm_version"] if module.name == "llvm" else ["llvm-project"]
    return []

def _get_llvm_version(mctx):
    module_selected_version = None

    for mod in mctx.modules:
        module_versions = [tag.llvm_version for tag in mod.tags.version]
        if len(module_versions) > 1:
            fail("Only one llvm.version(...) tag is allowed per module")

        if not module_versions:
            continue

        if getattr(mod, "is_root", False):
            return module_versions[0]

        module_selected_version = module_versions[0]

    if module_selected_version != None:
        return module_selected_version

    fail("Missing llvm.version(...): set llvm.version(llvm_version = \"<major>.<minor>.<patch>\") in your MODULE.bazel")

def _get_llvm_version_index(mctx):
    decoded = json.decode(mctx.read(Label(_DEFAULT_LLVM_VERSIONS_INDEX_FILE)))
    if type(decoded) != "dict":
        fail("Invalid llvm version index in '{}': expected top-level dict".format(_DEFAULT_LLVM_VERSIONS_INDEX_FILE))
    return decoded

def _get_llvm_targets(mctx):
    targets = {}
    for module in mctx.modules:
        for configure in module.tags.configure:
            for target in configure.targets:
                targets[target] = None
    return targets.keys()

def _llvm_impl(mctx):
    llvm_version = _get_llvm_version(mctx)
    llvm_version_index = _get_llvm_version_index(mctx)

    _llvm_version_repository(
        name = "llvm_version",
        llvm_version = llvm_version,
    )
    _create_llvm_project_repository(mctx, llvm_version, llvm_version_index, _get_llvm_targets(mctx))

    root_deps = _root_direct_deps(mctx)
    return mctx.extension_metadata(
        reproducible = True,
        root_module_direct_deps = root_deps if mctx.root_module_has_non_dev_dependency else [],
        root_module_direct_dev_deps = [] if mctx.root_module_has_non_dev_dependency else root_deps,
    )

_version_tag = tag_class(
    attrs = {
        "llvm_version": attr.string(mandatory = True),
    },
)

_configure_tag = tag_class(
    attrs = {
        "targets": attr.string_list(mandatory = True),
    },
)

_from_path_tag = tag_class(
    attrs = {
        "path": attr.string(mandatory = True),
    },
)

_from_git_tag = tag_class(
    attrs = {
        "remote": attr.string(mandatory = True),
        "commit": attr.string(default = ""),
        "tag": attr.string(default = ""),
        "branch": attr.string(default = ""),
        "shallow_since": attr.string(default = ""),
        "init_submodules": attr.bool(default = False),
        "recursive_init_submodules": attr.bool(default = False),
        "strip_prefix": attr.string(default = ""),
        "patches": attr.label_list(default = []),
        "patch_args": attr.string_list(default = ["-p0"]),
        "patch_cmds": attr.string_list(default = []),
        "patch_cmds_win": attr.string_list(default = []),
        "patch_tool": attr.string(default = ""),
        "verbose": attr.bool(default = False),
    },
)

_from_archive_tag = tag_class(
    attrs = {
        "default_patches": attr.bool(
            default = False,
            doc = "Apply the patches that the default source archive of llvm.version's release gets, with -p1, before remote_patches and patches.",
        ),
        "exclude_default_patches": attr.label_list(
            default = [],
            doc = "Default patches to skip, such as backports that the source already contains. Exclude any default patch that remote_patches also supplies; only patches is checked for duplicates.",
        ),
        "url": attr.string(default = ""),
        "urls": attr.string_list(default = []),
        "sha256": attr.string(default = ""),
        "integrity": attr.string(default = ""),
        "netrc": attr.string(default = ""),
        "auth_patterns": attr.string_dict(default = {}),
        "strip_prefix": attr.string(default = ""),
        "files": attr.string_keyed_label_dict(default = {}),
        "type": attr.string(default = ""),
        "patches": attr.label_list(default = []),
        "patch_strip": attr.int(default = 0),
        "patch_args": attr.string_list(default = ["-p0"]),
        "patch_cmds": attr.string_list(default = []),
        "patch_cmds_win": attr.string_list(default = []),
        "patch_tool": attr.string(default = ""),
        "canonical_id": attr.string(default = ""),
        "remote_file_urls": attr.string_list_dict(default = {}),
        "remote_file_integrity": attr.string_dict(default = {}),
        "remote_module_file_urls": attr.string_list(default = []),
        "remote_module_file_integrity": attr.string(default = ""),
        "remote_patches": attr.string_dict(default = {}),
        "remote_patch_strip": attr.int(default = 0),
        "includes": attr.string_list(default = []),
        "excludes": attr.string_list(default = []),
    },
)

llvm = module_extension(
    implementation = _llvm_impl,
    tag_classes = {
        "configure": _configure_tag,
        "version": _version_tag,
        "from_path": _from_path_tag,
        "from_git": _from_git_tag,
        "from_archive": _from_archive_tag,
    },
)
