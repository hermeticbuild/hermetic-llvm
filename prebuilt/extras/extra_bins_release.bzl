load("@tar.bzl//tar:tar.bzl", "tar")
load("//prebuilt:licenses.bzl", "extras_files")
load("//prebuilt:mtree.bzl", "mtree")

def extra_bins_release(name):
    files, srcs = extras_files({
        "@glibc-stubs-generator//:glibc-stubs-generator": "bin/glibc-stubs-generator",
        "@libstdcxx-stubs-generator//:libstdc++-stubs-generator": "bin/libstdcxx-stubs-generator",
        "@xpkgutil//:pkgutil": "bin/pkgutil",
    })

    mtree(
        name = name + "_mtree",
        files = files,
    )

    tar(
        name = name,
        srcs = srcs,
        args = [
            "--options",
            "zstd:compression-level=22",
        ],
        compress = "zstd",
        mtree = name + "_mtree",
    )
