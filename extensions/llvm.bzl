load("@bazel_skylib//lib:structs.bzl", "structs")
load("//private:llvm_project_archive.bzl", "llvm_project_archive")
load("//private:llvm_project_common.bzl", "default_source_excludes")
load("//private:llvm_project_from_git.bzl", "llvm_project_from_git")
load("//private:llvm_project_from_path.bzl", "llvm_project_from_path")

_DEFAULT_LLVM_VERSIONS_INDEX_FILE = "//:llvm_versions.json"

# Keep each major's filenames in application order. See 3rd_party/llvm-project/README.d.
# PR numbers refer to llvm/llvm-project. Status checked 2026-12-27.

# Merged llvm/llvm-project#233251 on 2026-11-12.
_FLANG_23_SOURCE_PATCH = "flang-rtbuilder-windows-gnu.patch"

_LLVM_21_SOURCE_PATCHES = [
    # Open llvm/llvm-project#203321.
    "lld-coff-thinlto-lazy-index.patch",
    # Local.
    "lld-coff-lto-weak-alias-prevailing.patch",
    # Open llvm/llvm-project#178425.
    "llvm-link-multicall.patch",
    # Merged llvm/llvm-project#149584, llvm/llvm-project#158365, llvm/llvm-project#169146, llvm/llvm-project#169450 + local changes.
    "llvm-bazel9.patch",
    # Merged llvm/llvm-project#171761 + local changes.
    "windows_link_and_genrule.patch",
    # Local.
    "bundle_resources_no_python.patch",
    # Merged llvm/llvm-project#152752. Included since LLVM 22.1.0.
    "no_zlib_genrule.patch",
    # Local.
    "no_rules_python.patch",
    # Merged llvm/llvm-project#182998. Included since LLVM 23.1.0.
    "llvm-windows-stack-size.patch",
    # Local.
    "clang-bazel-static-windows.patch",
    # Merged llvm/llvm-project#156547, llvm/llvm-project#157610. Included since LLVM 22.1.0.
    "libcxx-lgamma_r.patch",
    # Merged llvm/llvm-project#217694 on 2026-08-31.
    "libcxx-vcruntime-nothrow.patch",
    # Merged llvm/llvm-project#171761, llvm/llvm-project#217695.
    "llvm-bazel-blake3-windows-gnu.patch",
    # Merged llvm/llvm-project#217557 on 2026-08-20.
    "llvm-bazel-windows-arm64-config.patch",
    # Merged llvm/llvm-project#169146, llvm/llvm-project#169450. Included since LLVM 22.1.0.
    "llvm-compression-defines.patch",
    # Merged llvm/llvm-project#187023. Included since LLVM 23.1.0.
    "llvm-loop-invariant-dependence.patch",
    # Merged llvm/llvm-project#67757, llvm/llvm-project#207295 + local changes.
    "llvm-extra.patch",
    # Merged llvm/llvm-project#181582. Included since LLVM 23.1.0.
    "llvm-bzl-library.patch",
    # Open llvm/llvm-project#178294.
    "llvm-cov-multicall.patch",
    # Merged llvm/llvm-project#194763. Included since LLVM 23.1.0.
    "llvm-readtapi-multicall.patch",
    # Merged llvm/llvm-project#189495. Included since LLVM 23.1.0.
    "llvm-install-name-tool-output.patch",
    # Merged llvm/llvm-project#205846. Included since LLVM 23.1.0.
    "llvm-driver-tool-order.patch",
    # Merged llvm/llvm-project#177394. Included since LLVM 23.1.0.
    "llvm-dsymutil-corefoundation.patch",
    # Merged llvm/llvm-project#177042. Included since LLVM 23.1.0.
    "pfm-rules-cc-load.patch",
    # Merged llvm/llvm-project#189475 + local changes.
    "clang-hardlink-filenames.patch",
    # Local.
    "thinlto-roundtrip-before-codegen.patch",
    # Merged llvm/llvm-project#203739. Included since LLVM 23.1.0.
    "llvm-abi-breaking-checks.patch",
    # Local.
    "llvm-mimalloc.patch",
    # Merged llvm/llvm-project#223989 on 2026-09-21.
    "llvm-musl-stack-size.patch",
    # Open llvm/llvm-project#182202.
    "clang-prepend-arg-reexec.patch",
    # Local.
    "no_frontend_builtin_headers.patch",
    # Local.
    "llvm-driver-best-tool-match.patch",
    # Local.
    "lit_test_stub.patch",
    # Open llvm/llvm-project#203365.
    "lld-macho-thinlto-obj-path.patch",
    # Merged llvm/llvm-project#234322 on 2026-10-22.
    "thinlto-deterministic-index-value-ids.patch",
    # Merged llvm/llvm-project#218051 on 2026-08-21.
    "llvm-bazel-msvc-trapping-math.patch",
    # Merged llvm/llvm-project#240594 on 2026-11-10.
    "clang-modules-codegen-exclude-from-explicit-instantiation.patch",
    # Merged llvm/llvm-project#251337 on 2026-12-14.
    "llvm-enable-threads-flag.patch",
]

_LLVM_22_SOURCE_PATCHES = [
    # Merged llvm/llvm-project#222721. Included since LLVM 23.1.3.
    "llvm-macho-arm64e-x1.patch",
    # Open llvm/llvm-project#203321.
    "lld-coff-thinlto-lazy-index.patch",
    # Local.
    "lld-coff-lto-weak-alias-prevailing.patch",
    # Open llvm/llvm-project#178425.
    "llvm-link-multicall.patch",
    # Open llvm/llvm-project#177868 + local changes.
    "llvm-profdata-multicall.patch",
    # Open llvm/llvm-project#201730.
    "clang-format-multicall.patch",
    # Open llvm/llvm-project#201743.
    "clang-tidy-multicall.patch",
    # Open llvm/llvm-project#75867, llvm/llvm-project#76767 + local changes.
    "clangd-multicall.patch",
    # Merged llvm/llvm-project#171761 + local changes.
    "windows_link_and_genrule.patch",
    # Local.
    "bundle_resources_no_python.patch",
    # Local.
    "no_rules_python.patch",
    # Merged llvm/llvm-project#182998. Included since LLVM 23.1.0.
    "llvm-windows-stack-size.patch",
    # Local.
    "clang-bazel-static-windows.patch",
    # Local revert of llvm/llvm-project#169405.
    "libcxx-lgamma_r.patch",
    # Merged llvm/llvm-project#217694 on 2026-08-31.
    "libcxx-vcruntime-nothrow.patch",
    # Merged llvm/llvm-project#171761, llvm/llvm-project#217695.
    "llvm-bazel-blake3-windows-gnu.patch",
    # Merged llvm/llvm-project#217557 on 2026-08-20.
    "llvm-bazel-windows-arm64-config.patch",
    # Open llvm/llvm-project#224917.
    "llvm-bazel-libxml2.patch",
    # Merged llvm/llvm-project#187023. Included since LLVM 23.1.0.
    "llvm-loop-invariant-dependence.patch",
    # Merged llvm/llvm-project#67757, llvm/llvm-project#207295 + local changes.
    "llvm-extra.patch",
    # Merged llvm/llvm-project#181582. Included since LLVM 23.1.0.
    "llvm-bzl-library.patch",
    # Open llvm/llvm-project#178294.
    "llvm-cov-multicall.patch",
    # Merged llvm/llvm-project#194763. Included since LLVM 23.1.0.
    "llvm-readtapi-multicall.patch",
    # Merged llvm/llvm-project#189495. Included since LLVM 23.1.0.
    "llvm-install-name-tool-output.patch",
    # Merged llvm/llvm-project#205846. Included since LLVM 23.1.0.
    "llvm-driver-tool-order.patch",
    # Merged llvm/llvm-project#177394. Included since LLVM 23.1.0.
    "llvm-dsymutil-corefoundation.patch",
    # Merged llvm/llvm-project#177042. Included since LLVM 23.1.0.
    "pfm-rules-cc-load.patch",
    # Merged llvm/llvm-project#189475 + local changes.
    "clang-hardlink-filenames.patch",
    # Local.
    "thinlto-roundtrip-before-codegen.patch",
    # Merged llvm/llvm-project#203739. Included since LLVM 23.1.0.
    "llvm-abi-breaking-checks.patch",
    # Local.
    "llvm-mimalloc.patch",
    # Merged llvm/llvm-project#223989 on 2026-09-21.
    "llvm-musl-stack-size.patch",
    # Open llvm/llvm-project#182202.
    "clang-prepend-arg-reexec.patch",
    # Local.
    "no_frontend_builtin_headers.patch",
    # Local.
    "llvm-driver-best-tool-match.patch",
    # Local.
    "lit_test_stub.patch",
    # Open llvm/llvm-project#203365.
    "lld-macho-thinlto-obj-path.patch",
    # Merged llvm/llvm-project#234322 on 2026-10-22.
    "thinlto-deterministic-index-value-ids.patch",
    # Merged llvm/llvm-project#218051 on 2026-08-21.
    "llvm-bazel-msvc-trapping-math.patch",
    # Merged llvm/llvm-project#240594 on 2026-11-10.
    "clang-modules-codegen-exclude-from-explicit-instantiation.patch",
    # Merged llvm/llvm-project#251337 on 2026-12-14.
    "llvm-enable-threads-flag.patch",
]

_LLVM_23_SOURCE_PATCHES = [
    # Open llvm/llvm-project#254502.
    "llvm-support-private-headers.patch",
    # Merged llvm/llvm-project#226911 on 2026-10-19.
    "llvm-macho-thinlto-guid.patch",
    # Merged llvm/llvm-project#242742 on 2026-11-16.
    "dwarflinker-inlined-function-statics.patch",
    # Merged llvm/llvm-project#240432 on 2026-11-09.
    "dwarflinker-str-offsets-recloned-unit.patch",
    # Merged llvm/llvm-project#220109 on 2026-09-01.
    "acceltable-colliding-hash-order.patch",
    # Merged llvm/llvm-project#203424 on 2026-07-16 + local changes.
    "llvm-dwp-big-endian.patch",
    # Open llvm/llvm-project#255212.
    "llvm-dwp-contributing-byte-order.patch",
    # Open llvm/llvm-project#255508.
    "llvm-dwp-unitless-input.patch",
    # Merged llvm/llvm-project#222721. Included since LLVM 23.1.3.
    "llvm-macho-arm64e-x1.patch",
    # Local.
    "clang-bazel-static-windows.patch",
    # Merged llvm/llvm-project#217694 on 2026-08-31.
    "libcxx-vcruntime-nothrow.patch",
    # Open llvm/llvm-project#203321.
    "lld-coff-thinlto-lazy-index.patch",
    # Local.
    "lld-coff-lto-weak-alias-prevailing.patch",
    # Merged llvm/llvm-project#215299 on 2026-08-10.
    "llvm-http-windows-gnu.patch",
    # Merged llvm/llvm-project#217695 on 2026-08-21.
    "llvm-bazel-blake3-windows-clang-cl.patch",
    # Merged llvm/llvm-project#217557 on 2026-08-20.
    "llvm-bazel-windows-arm64-config.patch",
    # Open llvm/llvm-project#178425.
    "llvm-link-multicall.patch",
    # Open llvm/llvm-project#177868 + local changes.
    "llvm-profdata-multicall.patch",
    # Open llvm/llvm-project#201730.
    "clang-format-multicall.patch",
    # Open llvm/llvm-project#201743.
    "clang-tidy-multicall.patch",
    # Open llvm/llvm-project#75867, llvm/llvm-project#76767 + local changes.
    "clangd-multicall.patch",
    # Local.
    "bundle_resources_no_python.patch",
    # Local.
    "no_rules_python.patch",
    # Merged llvm/llvm-project#238034 on 2026-11-02.
    "instrumentor-template.patch",
    # Local.
    "llvm-extra.patch",
    # Open llvm/llvm-project#178294.
    "llvm-cov-multicall.patch",
    # Local.
    "thinlto-roundtrip-before-codegen.patch",
    # Open llvm/llvm-project#224917.
    "llvm-bazel-libxml2.patch",
    # Local.
    "llvm-mimalloc.patch",
    # Merged llvm/llvm-project#223989 on 2026-09-21.
    "llvm-musl-stack-size.patch",
    # Open llvm/llvm-project#182202.
    "clang-prepend-arg-reexec.patch",
    # Local.
    "no_frontend_builtin_headers.patch",
    # Local.
    "llvm-driver-best-tool-match.patch",
    # Local.
    "lit_test_stub.patch",
    # Open llvm/llvm-project#203365.
    "lld-macho-thinlto-obj-path.patch",
    # Merged llvm/llvm-project#234322 on 2026-10-22.
    "thinlto-deterministic-index-value-ids.patch",
    # Merged llvm/llvm-project#218051 on 2026-08-21.
    "llvm-bazel-msvc-trapping-math.patch",
    # Merged llvm/llvm-project#240594 on 2026-11-10.
    "clang-modules-codegen-exclude-from-explicit-instantiation.patch",
    # Merged llvm/llvm-project#251337 on 2026-12-14.
    "llvm-enable-threads-flag.patch",
]

# Merged llvm/llvm-project#243799, llvm/llvm-project#243800 + local changes.
_FLANG_RUNTIME_23_SOURCE_PATCH = "flang-runtime-build.patch"

# LLVM 24 preview.
_LLVM_24_SOURCE_PATCHES = [
    # Open llvm/llvm-project#254502.
    "llvm-support-private-headers.patch",
    # Open llvm/llvm-project#203321.
    "lld-coff-thinlto-lazy-index.patch",
    # Local.
    "lld-coff-lto-weak-alias-prevailing.patch",
    # Open llvm/llvm-project#178425 + local changes.
    "llvm-link-multicall.patch",
    # Open llvm/llvm-project#177868 + local changes.
    "llvm-profdata-multicall.patch",
    # Open llvm/llvm-project#201730.
    "clang-format-multicall.patch",
    # Open llvm/llvm-project#201743.
    "clang-tidy-multicall.patch",
    # Open llvm/llvm-project#75867, llvm/llvm-project#76767 + local changes.
    "clangd-multicall.patch",
    # Open llvm/llvm-project#178294.
    "llvm-cov-multicall.patch",
    # Local.
    "bundle_resources_no_python.patch",
    # Local.
    "llvm-extra.patch",
    # Local.
    "thinlto-roundtrip-before-codegen.patch",
    # Local.
    "llvm-bazel-libxml2.patch",
    # Local.
    "llvm-mimalloc.patch",
    # Local.
    "no_frontend_builtin_headers.patch",
    # Local.
    "llvm-driver-best-tool-match.patch",
    # Open llvm/llvm-project#203365.
    "lld-macho-thinlto-obj-path.patch",
    # Open llvm/llvm-project#255212.
    "llvm-dwp-contributing-byte-order.patch",
    # Open llvm/llvm-project#255508.
    "llvm-dwp-unitless-input.patch",
]

_LLVM_PATCHES_BY_MAJOR = {
    21: _LLVM_21_SOURCE_PATCHES,
    22: _LLVM_22_SOURCE_PATCHES,
    23: _LLVM_23_SOURCE_PATCHES,
    24: _LLVM_24_SOURCE_PATCHES,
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
                if source_patch != "llvm-macho-arm64e-x1.patch"
            ]
    if major == 23 and include_flang:
        patches = patches + [_FLANG_23_SOURCE_PATCH, _FLANG_RUNTIME_23_SOURCE_PATCH]

    return ["//3rd_party/llvm-project/{}.x/patches:{}".format(major, name) for name in patches]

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
    name = "runtime_platforms",
    srcs = ["runtime_platforms.bzl"],
    visibility = ["//visibility:public"],
)
""")
    rctx.file(
        "runtime_platforms.bzl",
        "RUNTIME_PLATFORM_LABELS = {}\n".format(repr(rctx.attr.runtime_platforms)),
    )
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
        "runtime_platforms": attr.string_dict(),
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

def _get_runtime_platforms(mctx):
    platforms = {}
    for module in mctx.modules:
        if not module.is_root:
            continue
        for tag in module.tags.runtime_platform:
            for target in tag.targets:
                if target in platforms:
                    fail("Multiple runtime platforms declared for {}".format(target))
                platforms[target] = tag.runtime

    # Nested runtime dependencies must stay on the first selected platform.
    for target, runtime in platforms.items():
        if runtime in platforms:
            fail("Runtime platform {} for {} is itself mapped".format(runtime, target))

    # str(Label) preserves the root module's repository mapping when the
    # generated .bzl file is loaded from a different repository.
    return {str(target): str(runtime) for target, runtime in platforms.items()}

def _llvm_impl(mctx):
    llvm_version = _get_llvm_version(mctx)
    llvm_version_index = _get_llvm_version_index(mctx)

    _llvm_version_repository(
        name = "llvm_version",
        llvm_version = llvm_version,
        runtime_platforms = _get_runtime_platforms(mctx),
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

_runtime_platform_tag = tag_class(
    doc = "The root module may share LLVM runtimes between platforms with identical runtime requirements.",
    attrs = {
        "runtime": attr.label(mandatory = True, doc = "Platform to use for building the runtimes."),
        "targets": attr.label_list(mandatory = True, allow_empty = False, doc = "Target platforms whose runtimes can use that platform."),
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
        "runtime_platform": _runtime_platform_tag,
        "from_git": _from_git_tag,
        "from_archive": _from_archive_tag,
    },
)
