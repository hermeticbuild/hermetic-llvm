"""Extracts the archives that make_archives.sh writes."""

load("//:http_bsdtar_archive.bzl", "http_bsdtar_archive")
load("//:http_pkg_archive.bzl", "http_pkg_archive")

def _macos_sdk_test_archives_impl(mctx):
    def url(file):
        return "file:///" + str(mctx.path(Label(file))).removeprefix("/")

    files = {"BUILD.bazel": "//tests/macos_sdk:archive.BUILD.bazel"}
    http_pkg_archive(
        name = "macos_sdk_test_pkg",
        dst = "sysroot",
        files = files,
        sha256 = "8848a85871157bedef93ea80fb31c46bc5d7977ccd22b60953851fc03d570d00",
        strip_prefix = "Payload/sdk",
        urls = [url("//tests/macos_sdk:sdk.pkg")],
    )
    http_bsdtar_archive(
        name = "macos_sdk_test_tar",
        add_prefix = "sysroot",
        files = files,
        replace_symlinks = True,
        sha256 = "f10ceedda375c155a3428cb8682da945fd9df34d86db794d4cf51df4d4d3ea29",
        strip_prefix = "sdk",
        urls = [url("//tests/macos_sdk:sdk.tar.xz")],
    )
    return mctx.extension_metadata(reproducible = True)

macos_sdk_test_archives = module_extension(_macos_sdk_test_archives_impl)
