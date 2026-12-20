load("@llvm_version//:version.bzl", "LLVM_VERSION_MAJOR")
load("@tar.bzl", "mtree_mutate", "mtree_spec", "tar")
load("//prebuilt:mtree.bzl", "mtree")
load("//tools:defs.bzl", "TOOLCHAIN_BINARIES")

_BUILTIN_HEADERS = "@llvm-project//clang:builtin_headers_files"

# Non-header files installed in Clang's resource directory.
_RESOURCE_DIR_FILES = {
    "@llvm-project//compiler-rt:asan_ignorelist": "lib/clang/{llvm_major}/share/asan_ignorelist.txt",
    "@llvm-project//compiler-rt:msan_ignorelist": "lib/clang/{llvm_major}/share/msan_ignorelist.txt",
}

_TAR_ARGS = [
    "--options",
    "zstd:compression-level=22",
]

def _builtin_headers_mtree(name):
    mtree_spec(
        name = name + "_",
        srcs = [_BUILTIN_HEADERS],
        tags = ["manual"],
    )

    mtree_mutate(
        name = name,
        mtree = name + "_",
        strip_prefix = "clang/lib/Headers",
        package_dir = "lib/clang/{}/include".format(LLVM_VERSION_MAJOR),
        tags = ["manual"],
    )

def _concat_mtrees(name, srcs):
    native.genrule(
        name = name,
        srcs = srcs,
        cmd = """\
            cat $(SRCS) > $(@)
        """,
        outs = [
            name + "_spec.mtree",
        ],
        tags = ["manual"],
    )

def llvm_release(
        name,
        bin_suffix = "",
        target_compatible_with = [],
        binary = "//toolchain/bootstrap/stage3:llvm"):
    binary_name = "llvm" + bin_suffix
    tool_suffix = "" if bin_suffix == ".com" else bin_suffix
    _builtin_headers_mtree(name = name + "_builtin_headers_mtree")

    bin_files = {
        binary: "bin/" + binary_name,
    } | _RESOURCE_DIR_FILES

    mtree(
        name = name + "_bins_mtree",
        files = bin_files,
        symlinks = {
            "bin/" + tool + tool_suffix: binary_name
            for tool in ["clang-{llvm_major}"] + TOOLCHAIN_BINARIES
        },
        format = {
            "llvm_major": LLVM_VERSION_MAJOR,
        },
        tags = ["manual"],
    )

    _concat_mtrees(
        name = name + "_mtree",
        srcs = [
            name + "_bins_mtree",
            name + "_builtin_headers_mtree",
        ],
    )

    tar(
        name = name,
        srcs = bin_files.keys() + [_BUILTIN_HEADERS],
        args = _TAR_ARGS,
        compress = "zstd",
        mtree = name + "_mtree",
        tags = ["manual"],
        target_compatible_with = target_compatible_with,
    )

def llvm_resource_dir_release(name):
    """Packages Clang's resource directory exactly as llvm_release installs it.

    Every minimal archive carries the same lib/clang/<major> tree. Publishing
    it on its own lets toolchains share one copy whose path does not depend on
    the execution platform.

    Args:
        name: Name of the resulting tar target.
    """
    _builtin_headers_mtree(name = name + "_builtin_headers_mtree")

    mtree(
        name = name + "_files_mtree",
        files = _RESOURCE_DIR_FILES,
        format = {
            "llvm_major": LLVM_VERSION_MAJOR,
        },
        tags = ["manual"],
    )

    _concat_mtrees(
        name = name + "_mtree",
        srcs = [
            name + "_files_mtree",
            name + "_builtin_headers_mtree",
        ],
    )

    tar(
        name = name,
        srcs = _RESOURCE_DIR_FILES.keys() + [_BUILTIN_HEADERS],
        args = _TAR_ARGS,
        compress = "zstd",
        mtree = name + "_mtree",
        tags = ["manual"],
    )
