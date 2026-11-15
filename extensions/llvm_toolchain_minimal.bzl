"""Module extension that declares LLVM minimal prebuilt toolchain repositories."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive")
load("@llvm_version//:version.bzl", "LLVM_VERSION")

DEFAULT_LLVM_TOOLCHAIN_MINIMAL_INDEX_FILE = "//extensions:llvm_toolchain_minimal_index.json"

_TARGETS = [
    "darwin-amd64",
    "darwin-arm64",
    "linux-amd64-musl",
    "linux-arm64-musl",
    "windows-amd64",
    "windows-arm64",
]

def _repo_target(target):
    return target.replace("-musl", "")

def _repo_name(target):
    return "llvm-toolchain-minimal-{target}".format(
        target = _repo_target(target),
    )

def _build_file(target):
    if target.startswith("windows-"):
        return Label("//toolchain/llvm:llvm_release_windows.BUILD.bazel")
    return Label("//toolchain/llvm:llvm_release.BUILD.bazel")

def _get_index(module_ctx):
    index_file = Label(DEFAULT_LLVM_TOOLCHAIN_MINIMAL_INDEX_FILE)
    dependency_index_file = None

    for module in module_ctx.modules:
        index_files = [index.file for index in module.tags.index]
        if len(index_files) > 1:
            fail("Only 1 llvm_toolchain_minimal.index(...) tag is allowed per module")

        if not index_files:
            continue

        if module.is_root:
            index_file = index_files[0]
            break

        dependency_index_file = index_files[0]

    if dependency_index_file != None and index_file == Label(DEFAULT_LLVM_TOOLCHAIN_MINIMAL_INDEX_FILE):
        index_file = dependency_index_file

    return json.decode(module_ctx.read(module_ctx.path(index_file)), default = None)

def _release_key(index):
    latest_by_llvm_version = index.get("latest_by_llvm_version", {})
    release_key = latest_by_llvm_version.get(LLVM_VERSION)
    if release_key != None:
        return release_key

    # Keep default_prebuilt_llvm_version as the bootstrap seed when LLVM_VERSION
    # does not have an indexed prebuilt release.
    default_prebuilt_llvm_version = index.get("default_prebuilt_llvm_version")
    if default_prebuilt_llvm_version == None:
        fail("LLVM {} has no minimal prebuilt release and the index has no default_prebuilt_llvm_version".format(LLVM_VERSION))

    # buildifier: disable=print
    print("WARNING: LLVM {} has no indexed minimal prebuilt release; using default_prebuilt_llvm_version {} as the bootstrap seed".format(
        LLVM_VERSION,
        default_prebuilt_llvm_version,
    ))

    release_key = latest_by_llvm_version.get(default_prebuilt_llvm_version)
    if release_key == None:
        fail("Default prebuilt LLVM version {} has no minimal prebuilt release".format(default_prebuilt_llvm_version))

    return release_key

def _release_repo_specs(archives):
    return {
        _repo_name(target): struct(
            build_file = _build_file(target),
            exec_os = {"darwin": "macos"}.get(target.split("-")[0], target.split("-")[0]),
            exec_cpu = {"amd64": "x86_64", "arm64": "aarch64"}[target.split("-")[1]],
            sha256 = archives[target]["sha256"],
            urls = [archives[target]["url"]],
        )
        for target in _TARGETS
    }

# Release entry holding the headers-only Clang resource directory archive.
_RESOURCE_DIR_KEY = "resource-dir"
_RESOURCE_DIR_REPO_NAME = "llvm-toolchain-minimal-resource-dir"
# Clang's intrinsic headers are tied to the compiler version. Expose a distinct
# directory so Cosmopolitan keeps its own C library headers ahead of Clang's
# generic C library wrappers.
_COSMO_INTRINSICS = [
    "arm_*.h",
    "*intrin.h",
    "__wmmintrin_*.h",
    "velintrin_*.h",
    "cpuid.h",
    "mm_malloc.h",
]

def _cosmo_intrinsics_command(exec_os):
    if exec_os == "windows":
        return []
    return ["""set -e
mkdir cosmo_intrinsics_include
for include in lib/clang/*/include; do
  for header in {patterns}; do
    if [ -f "$header" ]; then
      cp "$header" cosmo_intrinsics_include/
    fi
  done
done
""".format(patterns = " ".join(['"$include"/' + pattern for pattern in _COSMO_INTRINSICS]))]

def _llvm_toolchain_minimal_impl(module_ctx):
    index = _get_index(module_ctx)
    release = index["releases"][_release_key(index)]
    repo_specs = _release_repo_specs(release)

    # Every minimal archive installs the same lib/clang/<N> tree beside its
    # compiler. When the release also publishes that tree on its own, all
    # compilers share it, so the paths recorded in their outputs do not depend
    # on the execution platform. Older releases keep their own copy.
    resource_dir = release.get(_RESOURCE_DIR_KEY)
    resource_dir_repo = ""
    if resource_dir != None:
        resource_dir_repo = _RESOURCE_DIR_REPO_NAME
        http_archive(
            name = resource_dir_repo,
            build_file = Label("//toolchain/llvm:llvm_resource_dir.BUILD.bazel"),
            sha256 = resource_dir["sha256"],
            urls = [resource_dir["url"]],
        )

    for repo_name, spec in repo_specs.items():
        http_archive(
            name = repo_name,
            build_file_content = module_ctx.read(spec.build_file).format(
                exec_os = spec.exec_os,
                exec_cpu = spec.exec_cpu,
                resource_dir_repo = resource_dir_repo,
            ),
            patch_cmds = _cosmo_intrinsics_command(spec.exec_os),
            sha256 = spec.sha256,
            urls = spec.urls,
        )

    metadata_kwargs = {}
    if bazel_features.external_deps.extension_metadata_has_reproducible:
        metadata_kwargs["reproducible"] = True

    root_uses_extension = any([module.is_root for module in module_ctx.modules])
    root_direct_deps = sorted(repo_specs.keys()) if root_uses_extension else []
    root_direct_dev_deps = []
    if not module_ctx.root_module_has_non_dev_dependency:
        root_direct_dev_deps = root_direct_deps
        root_direct_deps = []

    return module_ctx.extension_metadata(
        root_module_direct_deps = root_direct_deps,
        root_module_direct_dev_deps = root_direct_dev_deps,
        **metadata_kwargs
    )

_index_tag = tag_class(
    attrs = {
        "file": attr.label(
            allow_single_file = True,
            default = Label(DEFAULT_LLVM_TOOLCHAIN_MINIMAL_INDEX_FILE),
        ),
    },
)

llvm_toolchain_minimal = module_extension(
    implementation = _llvm_toolchain_minimal_impl,
    doc = "Declares version-neutral minimal prebuilt compiler repositories for the LLVM version selected by llvm.",
    tag_classes = {
        "index": _index_tag,
    },
)
