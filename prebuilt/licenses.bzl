"""License files shipped alongside the executables in release archives."""

load("@llvm_version//:version.bzl", "LLVM_VERSION_MAJOR")

visibility("//prebuilt/...")

_LLVM_SUPPORT = [
    "llvm/blake3.txt",
    "llvm/regex.txt",
    "llvm/support.txt",
    "runtimes/zlib-ng.txt",
    "runtimes/zstd.txt",
] + (["runtimes/xz.txt"] if int(LLVM_VERSION_MAJOR) >= 24 else [])

_LIBCXX = [
    "llvm/libcxx.txt",
    "llvm/libcxxabi.txt",
    "llvm/libunwind.txt",
]

def _archive_files(package, files, common, platform_files):
    # Derive the mtree and tar inputs from the same platform-specific list.
    prefix = "share/licenses/{}/".format(package)
    paths = {}
    for platform, extra in platform_files.items():
        paths[platform] = files | {":LICENSES.md": prefix + "README.md"} | {
            "//3rd_party/licenses:" + path: prefix + path
            for path in common + extra
        }
    return select(paths), select({platform: mapping.keys() for platform, mapping in paths.items()})

def compiler_files(package, files):
    """Adds compiler and host runtime notices to a release.

    Args:
        package: The compiler package, "llvm" or "flang".
        files: Map of input labels to their paths in the archive.

    Returns:
        The platform-specific mtree file map and corresponding tar inputs.
    """
    common = _LLVM_SUPPORT
    allocator = []
    if package == "llvm":
        # Clang and compiler-rt already travel with the resource directory.
        common = common + ["llvm/lld.txt"]
        if int(LLVM_VERSION_MAJOR) >= 22:
            common = common + ["runtimes/libxml2.txt"]
        allocator = ["runtimes/mimalloc.txt"]
    else:
        common = common + ["llvm/clang.txt", "llvm/compiler-rt.txt"]

    return _archive_files(package, files, common, {
        "//constraints/libc:musl": _LIBCXX + ["runtimes/musl.txt"] + allocator,
        "@platforms//os:macos": allocator,
        "//constraints/windows/abi:gnu": _LIBCXX + ["runtimes/mingw.txt"],
        "//constraints/windows/abi:msvc": ["llvm/libcxx.txt"],
        "//conditions:default": [],
    })

def extras_files(files):
    """Adds the Zig generators' and archive reader's third-party notices.

    Args:
        files: Map of input labels to their paths in the archive.

    Returns:
        The platform-specific mtree file map and corresponding tar inputs.
    """
    common = [
        "extras/bzip2.txt",
        "extras/glibc-stubs-generator.txt",
        "extras/libarchive-notices.txt",
        "extras/libarchive-pbzx.txt",
        "extras/libarchive.txt",
        "extras/libstdcxx-stubs-generator.txt",
        "extras/lz4.txt",
        "extras/wyhash.txt",
        "extras/zig-compiler-rt.txt",
        "extras/zig.txt",
        "extras/zlib.txt",
        "llvm/compiler-rt.txt",
        "llvm/llvm.txt",
        "runtimes/libxml2.txt",
        # Zig's compiler runtime includes math routines ported from musl.
        "runtimes/musl.txt",
        "runtimes/xz.txt",
        "runtimes/zstd.txt",
        "sources/Apache-2.0.txt",
    ]
    return _archive_files("extras", files, common, {
        "@platforms//os:windows": ["extras/libarchive-windows.txt", "runtimes/mingw.txt"],
        "//conditions:default": ["extras/mbedtls.txt"],
    })
