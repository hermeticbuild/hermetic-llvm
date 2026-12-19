load("@llvm_version//:version.bzl", "LLVM_VERSION_MAJOR")

# These tools have multicall entry points in the LLVM 23 overlay.
OFFLOAD_TOOLS = [
    "clang-linker-wrapper",
    "clang-offload-bundler",
    "llvm-offload-binary",
] if int(LLVM_VERSION_MAJOR) == 23 else []

# Clang invokes the wrapper during compilation. The wrapper itself runs Clang
# and the bundler, which also looks for llvm-objcopy beside the driver.
OFFLOAD_BINARIES = OFFLOAD_TOOLS + ["clang", "ld.lld", "lld", "llvm-objcopy"] if OFFLOAD_TOOLS else []

TOOLCHAIN_BINARIES = [
    "c++filt",
    "clang",
    "clang++",
    "clang-cl",
    "clang-cpp",
    "clang-format",
    "clang-tidy",
    "clangd",
    "clang-scan-deps",
    "dsymutil",
    "gcov",
    "lld",
    "ld.lld",
    "ld64.lld",
    "lld-link",
    "wasm-ld",
    "llvm-addr2line",
    "llvm-ar",
    "llvm-bitcode-strip",
    "llvm-cgdata",
    "llvm-cov",
    "llvm-cxxfilt",
    "llvm-debuginfod-find",
    "llvm-dlltool",
    "llvm-dwp",
    "llvm-gsymutil",
    "llvm-ifs",
    "llvm-install-name-tool",
    "llvm-lib",
    "llvm-libtool-darwin",
    "llvm-link",
    "llvm-lipo",
    "llvm-ml",
    "llvm-mt",
    "llvm-nm",
    "llvm-objcopy",
    "llvm-objdump",
    "llvm-otool",
    "llvm-profdata",
    "llvm-ranlib",
    "llvm-rc",
    "llvm-readelf",
    "llvm-readobj",
    "llvm-readtapi",
    "llvm-size",
    "llvm-strip",
    "llvm-symbolizer",
    "llvm-windres",
    "sancov",
] + OFFLOAD_TOOLS
