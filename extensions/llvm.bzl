load("@bazel_skylib//lib:structs.bzl", "structs")
load("//private:llvm_project_archive.bzl", "llvm_project_archive")
load("//private:llvm_project_common.bzl", "default_source_excludes")
load("//private:llvm_project_from_git.bzl", "llvm_project_from_git")
load("//private:llvm_project_from_path.bzl", "llvm_project_from_path")

_DEFAULT_LLVM_VERSIONS_INDEX_FILE = "//:llvm_versions.json"
_FLANG_23_SOURCE_PATCH = "//3rd_party/llvm-project/23.x/patches:flang-rtbuilder-windows-gnu.patch"

_DEFAULT_SOURCE_PATCHES = [
    "//3rd_party/llvm-project/x.x/patches:llvm-mimalloc.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-musl-stack-size.patch",
    "//3rd_party/llvm-project/x.x/patches:clang-prepend-arg-reexec.patch",
    "//3rd_party/llvm-project/x.x/patches:no_frontend_builtin_headers.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-driver-best-tool-match.patch",
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-symbolizer_skip_cxa_atexit.patch",
    "//3rd_party/llvm-project/x.x/patches:lit_test_stub.patch",
    "//3rd_party/llvm-project/x.x/patches:lld-macho-thinlto-obj-path.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-msvc-trapping-math.patch",
    "//3rd_party/llvm-project/x.x/patches:clang-modules-codegen-exclude-from-explicit-instantiation.patch",
    # Upstream as llvm/llvm-project#251337.
    "//3rd_party/llvm-project/x.x/patches:llvm-enable-threads-flag.patch",
    # Pending upstream.
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-ppc-double-double-limits.patch",
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-ppc-share-qadd-qsub.patch",
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-ppc-dd-arith-overflow.patch",
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-ppc-dd-subnormal.patch",
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-ppc-dd-qmul-tiny.patch",
    "//3rd_party/llvm-project/x.x/patches:compiler-rt-ppc-floattitf-monotone.patch",
]

_BEFORE_23_SOURCE_PATCHES = [
    "//3rd_party/llvm-project/before23.x/patches:llvm-extra.patch",
    "//3rd_party/llvm-project/before23.x/patches:llvm-bzl-library.patch",
    "//3rd_party/llvm-project/before23.x/patches:llvm-cov-multicall.patch",
    "//3rd_party/llvm-project/before23.x/patches:llvm-readtapi-multicall.patch",
    "//3rd_party/llvm-project/before23.x/patches:llvm-install-name-tool-output.patch",
    "//3rd_party/llvm-project/before23.x/patches:llvm-driver-tool-order.patch",
    "//3rd_party/llvm-project/before23.x/patches:llvm-dsymutil-corefoundation.patch",
    "//3rd_party/llvm-project/before23.x/patches:pfm-rules-cc-load.patch",
    "//3rd_party/llvm-project/before23.x/patches:clang-hardlink-filenames.patch",
    "//3rd_party/llvm-project/before23.x/patches:thinlto-roundtrip-before-codegen.patch",
    "//3rd_party/llvm-project/before23.x/patches:llvm-abi-breaking-checks.patch",
    "//3rd_party/llvm-project/before23.x/patches:knownfpclass-verified-semantics.patch",
    "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-constant-bitcast.patch",
]

_LLVM_21_SOURCE_PATCHES = [
    "//3rd_party/llvm-project/21.x/patches:lld-coff-thinlto-lazy-index.patch",
    "//3rd_party/llvm-project/21.x/patches:lld-coff-lto-weak-alias-prevailing.patch",
    "//3rd_party/llvm-project/21.x/patches:llvm-link-multicall.patch",
    "//3rd_party/llvm-project/21.x/patches:llvm-bazel9.patch",
    "//3rd_party/llvm-project/21.x/patches:windows_link_and_genrule.patch",
    "//3rd_party/llvm-project/21.x/patches:bundle_resources_no_python.patch",
    "//3rd_party/llvm-project/21.x/patches:no_zlib_genrule.patch",
    "//3rd_party/llvm-project/21.x/patches:no_rules_python.patch",
    "//3rd_party/llvm-project/21.x/patches:llvm-windows-stack-size.patch",
    "//3rd_party/llvm-project/21.x/patches:clang-bazel-static-windows.patch",
    "//3rd_party/llvm-project/21.x/patches:libcxx-lgamma_r.patch",
    "//3rd_party/llvm-project/x.x/patches:libcxx-vcruntime-nothrow.patch",
    "//3rd_party/llvm-project/21.x/patches:llvm-bazel-blake3-windows-gnu.patch",
    "//3rd_party/llvm-project/21.x/patches:llvm-bazel-windows-arm64-config.patch",
    "//3rd_party/llvm-project/21.x/patches:llvm-compression-defines.patch",
    "//3rd_party/llvm-project/21.x/patches:apfloat-ppc-double-double-integer-conversions.patch",
    # Pending upstream; LLVM 24 needs it too.
    "//3rd_party/llvm-project/21.x/patches:clang-ppcf128-bit-cast-byte-order.patch",
    "//3rd_party/llvm-project/21.x/patches:sdag-ppcf128-fabs.patch",
    "//3rd_party/llvm-project/21.x/patches:apfloat-ppcf128-scalbn-inf.patch",
    "//3rd_party/llvm-project/21.x/patches:apfloat-ppcf128-nonfinite-low.patch",
    "//3rd_party/llvm-project/21.x/patches:apfloat-ppcf128-sign-bit-not-msb.patch",
    "//3rd_party/llvm-project/23.x/patches:sdag-ppcf128-copysign.patch",
    "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-fabs-no-compare.patch",
    "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-demanded-bits.patch",
] + _BEFORE_23_SOURCE_PATCHES + _DEFAULT_SOURCE_PATCHES

_LLVM_22_SOURCE_PATCHES = [
    "//3rd_party/llvm-project/x.x/patches:llvm-macho-arm64e-x1.patch",
    "//3rd_party/llvm-project/22.x/patches:lld-coff-thinlto-lazy-index.patch",
    "//3rd_party/llvm-project/22.x/patches:lld-coff-lto-weak-alias-prevailing.patch",
    "//3rd_party/llvm-project/22.x/patches:llvm-link-multicall.patch",
    "//3rd_party/llvm-project/22.x/patches:llvm-profdata-multicall.patch",
    "//3rd_party/llvm-project/22.x/patches:clang-format-multicall.patch",
    "//3rd_party/llvm-project/22.x/patches:clang-tidy-multicall.patch",
    "//3rd_party/llvm-project/22.x/patches:clangd-multicall.patch",
    "//3rd_party/llvm-project/22.x/patches:windows_link_and_genrule.patch",
    "//3rd_party/llvm-project/22.x/patches:bundle_resources_no_python.patch",
    "//3rd_party/llvm-project/22.x/patches:no_rules_python.patch",
    "//3rd_party/llvm-project/22.x/patches:llvm-windows-stack-size.patch",
    "//3rd_party/llvm-project/22.x/patches:clang-bazel-static-windows.patch",
    "//3rd_party/llvm-project/22.x/patches:libcxx-lgamma_r.patch",
    "//3rd_party/llvm-project/x.x/patches:libcxx-vcruntime-nothrow.patch",
    "//3rd_party/llvm-project/22.x/patches:llvm-bazel-blake3-windows-gnu.patch",
    "//3rd_party/llvm-project/22.x/patches:llvm-bazel-windows-arm64-config.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-libxml2.patch",
    # Pending upstream.
    "//3rd_party/llvm-project/x.x/patches:apfloat-ppc-double-double-to-integer-sum.patch",
    # Pending upstream; LLVM 24 needs it too.
    "//3rd_party/llvm-project/22.x/patches:clang-ppcf128-bit-cast-byte-order.patch",
    "//3rd_party/llvm-project/22.x/patches:sdag-ppcf128-fabs.patch",
    "//3rd_party/llvm-project/x.x/patches:apfloat-ppcf128-scalbn-inf.patch",
    "//3rd_party/llvm-project/22.x/patches:apfloat-ppcf128-nonfinite-low.patch",
    "//3rd_party/llvm-project/22.x/patches:apfloat-ppcf128-sign-bit-not-msb.patch",
    "//3rd_party/llvm-project/23.x/patches:sdag-ppcf128-copysign.patch",
    "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-fabs-no-compare.patch",
    "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-demanded-bits.patch",
] + _BEFORE_23_SOURCE_PATCHES + _DEFAULT_SOURCE_PATCHES

_LLVM_23_SOURCE_PATCHES = [
    "//3rd_party/llvm-project/23.x/patches:llvm-support-private-headers.patch",
    "//3rd_party/llvm-project/23.x/patches:llvm-macho-thinlto-guid.patch",
    "//3rd_party/llvm-project/23.x/patches:dwarflinker-inlined-function-statics.patch",
    "//3rd_party/llvm-project/23.x/patches:dwarflinker-str-offsets-recloned-unit.patch",
    "//3rd_party/llvm-project/23.x/patches:acceltable-colliding-hash-order.patch",
    "//3rd_party/llvm-project/23.x/patches:llvm-dwp-big-endian.patch",
    # Pending upstream; LLVM 24 needs it too.
    "//3rd_party/llvm-project/23.x/patches:llvm-dwp-contributing-byte-order.patch",
    "//3rd_party/llvm-project/23.x/patches:llvm-dwp-unitless-input.patch",
    "//3rd_party/llvm-project/23.x/patches:knownfpclass-verified-semantics.patch",
    "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-constant-bitcast.patch",
    # Pending upstream; LLVM 24 needs it too.
    "//3rd_party/llvm-project/x.x/patches:apfloat-ppc-double-double-to-integer-sum.patch",
    # Pending upstream; LLVM 24 needs it too, rebased.
    "//3rd_party/llvm-project/23.x/patches:clang-ppcf128-bit-cast-byte-order.patch",
    "//3rd_party/llvm-project/23.x/patches:sdag-ppcf128-fabs.patch",
    "//3rd_party/llvm-project/x.x/patches:apfloat-ppcf128-scalbn-inf.patch",
    "//3rd_party/llvm-project/23.x/patches:apfloat-ppcf128-nonfinite-low.patch",
    "//3rd_party/llvm-project/23.x/patches:apfloat-ppcf128-sign-bit-not-msb.patch",
    "//3rd_party/llvm-project/23.x/patches:sdag-ppcf128-copysign.patch",
    "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-fabs-no-compare.patch",
    "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-demanded-bits.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-macho-arm64e-x1.patch",
    "//3rd_party/llvm-project/x.x/patches:clang-bazel-static-windows.patch",
    "//3rd_party/llvm-project/x.x/patches:libcxx-vcruntime-nothrow.patch",
    "//3rd_party/llvm-project/22.x/patches:lld-coff-thinlto-lazy-index.patch",
    "//3rd_party/llvm-project/23.x/patches:lld-coff-lto-weak-alias-prevailing.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-http-windows-gnu.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-blake3-windows-clang-cl.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-windows-arm64-config.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-link-multicall.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-profdata-multicall.patch",
    "//3rd_party/llvm-project/x.x/patches:clang-format-multicall.patch",
    "//3rd_party/llvm-project/x.x/patches:clang-tidy-multicall.patch",
    "//3rd_party/llvm-project/x.x/patches:clangd-multicall.patch",
    "//3rd_party/llvm-project/22.x/patches:bundle_resources_no_python.patch",
    "//3rd_party/llvm-project/x.x/patches:no_rules_python.patch",
    "//3rd_party/llvm-project/23.x/patches:instrumentor-template.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-extra.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-cov-multicall.patch",
    "//3rd_party/llvm-project/x.x/patches:thinlto-roundtrip-before-codegen.patch",
    "//3rd_party/llvm-project/x.x/patches:llvm-bazel-libxml2.patch",
] + _DEFAULT_SOURCE_PATCHES

_FLANG_RUNTIME_23_SOURCE_PATCH = "//3rd_party/llvm-project/23.x/patches:flang-runtime-build.patch"

# Patches that are rebased onto LLVM 24.
_LLVM_24_REBASED_PATCHES = {
    "//3rd_party/llvm-project/23.x/patches:" + name: "//3rd_party/llvm-project/x.x/patches:" + name
    for name in [
        "clang-ppcf128-bit-cast-byte-order.patch",
        "apfloat-ppcf128-sign-bit-not-msb.patch",
        "sdag-ppcf128-copysign.patch",
    ]
}

_LLVM_PATCHES_BY_MAJOR = {
    21: _LLVM_21_SOURCE_PATCHES,
    22: _LLVM_22_SOURCE_PATCHES,
    23: _LLVM_23_SOURCE_PATCHES,
    # So that anyone can test with the next LLVM major easily.
    # LLVM 24 includes arm64e.x1 support, the instrumentor template rule, the
    # fix for homing functions excluded from explicit instantiation, the
    # dsymutil determinism fixes and the llvm-dwp big-endian fix.
    # LLVM 24 also restricts known bits deductions to verified FP formats,
    # keeps the doubles of a ppc_fp128 constant bitcast in order and has the
    # ppc_fp128 fabs, scalbn and non-finite low-order double fixes.
    24: [
        _LLVM_24_REBASED_PATCHES.get(patch, patch)
        for patch in _LLVM_23_SOURCE_PATCHES
        if patch not in (
            "//3rd_party/llvm-project/x.x/patches:llvm-macho-arm64e-x1.patch",
            "//3rd_party/llvm-project/23.x/patches:instrumentor-template.patch",
            "//3rd_party/llvm-project/x.x/patches:clang-modules-codegen-exclude-from-explicit-instantiation.patch",
            "//3rd_party/llvm-project/23.x/patches:dwarflinker-inlined-function-statics.patch",
            "//3rd_party/llvm-project/23.x/patches:dwarflinker-str-offsets-recloned-unit.patch",
            "//3rd_party/llvm-project/23.x/patches:acceltable-colliding-hash-order.patch",
            "//3rd_party/llvm-project/23.x/patches:llvm-dwp-big-endian.patch",
            "//3rd_party/llvm-project/23.x/patches:knownfpclass-verified-semantics.patch",
            "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-constant-bitcast.patch",
            "//3rd_party/llvm-project/23.x/patches:sdag-ppcf128-fabs.patch",
            "//3rd_party/llvm-project/x.x/patches:apfloat-ppcf128-scalbn-inf.patch",
            "//3rd_party/llvm-project/23.x/patches:apfloat-ppcf128-nonfinite-low.patch",
        )
    ] + [
        # Pending upstream.
        "//3rd_party/llvm-project/x.x/patches:sdag-ppcf128-demanded-bits-known-bits.patch",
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

bzl_library(
    name = "targets",
    srcs = ["targets.bzl"],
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

    # The backends llvm.configure() requests. A separate file, so that loading
    # the version does not depend on them.
    rctx.file("targets.bzl", "LLVM_TARGETS = {}\n".format(repr(rctx.attr.llvm_targets)))
    return rctx.repo_metadata(reproducible = True)

_llvm_version_repository = repository_rule(
    implementation = _llvm_version_repository_impl,
    attrs = {
        "llvm_targets": attr.string_list(mandatory = True),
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

    llvm_targets = _get_llvm_targets(mctx)
    _llvm_version_repository(
        name = "llvm_version",
        llvm_targets = llvm_targets,
        llvm_version = llvm_version,
    )
    _create_llvm_project_repository(mctx, llvm_version, llvm_version_index, llvm_targets)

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
