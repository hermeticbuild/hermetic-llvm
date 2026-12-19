load("//:http_bsdtar_archive.bzl", "http_bsdtar_archive")
load("//runtimes/cosmo/source:headers.bzl", "cosmopolitan_source")

_COSMOPOLITAN_VERSION = "5.1.0"

def _cosmopolitan_impl(ctx):
    http_bsdtar_archive(
        name = "cosmopolitan_sdk",
        build_file = Label("//runtimes/cosmo:sdk.BUILD.bazel"),
        patches = ["//runtimes/cosmo/source/patches:libcxx.patch"],
        sha256 = "5b315854a1700760dbb9bd4b0278e924b55cbc368d233cce429c7e6d0ea2ca69",
        urls = ["https://github.com/jart/cosmopolitan/releases/download/{0}/cosmocc-{0}.zip".format(_COSMOPOLITAN_VERSION)],
        includes = [
            "LICENSE*",
            "include/*",
            "bin/ape-arm64.elf",
            "bin/ape-x86_64.elf",
            "bin/ape-x86_64.macho",
            "libexec/gcc/*-linux-cosmo/*/ld",
            "*-linux-cosmo/lib/*.a",
        ],
        excludes = ["*-linux-cosmo/lib/*/*"],
    )
    cosmopolitan_source(
        name = "cosmopolitan_source",
        build_file = Label("//runtimes/cosmo/source:cosmopolitan.BUILD.bazel"),
        sdk_build_file = "@cosmopolitan_sdk//:BUILD.bazel",
        sha256 = "70fef3cae4647114a43517f06ecc2649bd720659f4e9721fb93b7efbd6ed67ef",
        strip_prefix = "cosmopolitan-" + _COSMOPOLITAN_VERSION,
        urls = ["https://github.com/jart/cosmopolitan/archive/refs/tags/{}.tar.gz".format(_COSMOPOLITAN_VERSION)],
        patches = [
            "//runtimes/cosmo/source/patches:aarch64-syscall.patch",
            "//runtimes/cosmo/source/patches:apelink-symtab.patch",
            "//runtimes/cosmo/source/patches:atomic-pointers.patch",
            "//runtimes/cosmo/source/patches:clang-assembly.patch",
            "//runtimes/cosmo/source/patches:clang-declarations.patch",
            "//runtimes/cosmo/source/patches:clang-floating-point.patch",
            "//runtimes/cosmo/source/patches:clang-intrinsics.patch",
            "//runtimes/cosmo/source/patches:clang-setjmp.patch",
            "//runtimes/cosmo/source/patches:eh-frame-hdr.patch",
            "//runtimes/cosmo/source/patches:elfwriter-resize.patch",
            "//runtimes/cosmo/source/patches:fixupobj-section-bound.patch",
            "//runtimes/cosmo/source/patches:getnameinfo.patch",
            "//runtimes/cosmo/source/patches:guard-nt-import.patch",
            "//runtimes/cosmo/source/patches:libcxx.patch",
            "//runtimes/cosmo/source/patches:pthread-mutex.patch",
            "//runtimes/cosmo/source/patches:tlscc-filter.patch",
            "//runtimes/cosmo/source/patches:xnu-thread.patch",
            "//runtimes/cosmo/source/patches:zipobj-mode.patch",
        ],
        patch_strip = 1,
    )
    return ctx.extension_metadata(
        reproducible = True,
        root_module_direct_deps = ["cosmopolitan_sdk", "cosmopolitan_source"],
        root_module_direct_dev_deps = [],
    )

cosmopolitan = module_extension(
    implementation = _cosmopolitan_impl,
    doc = "Imports the Cosmopolitan release SDK and sources for the Bazel SDK build.",
)
