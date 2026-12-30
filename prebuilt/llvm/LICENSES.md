# LLVM toolchain notices

The matching LLVM, Clang and compiler-rt licenses are in
`lib/clang/<major>/share/` at the archive root. The Clang text also covers
clang-tools-extra in LLVM 22 and later. Individual headers retain their notices.

The files beside this index cover the host executable.

- `llvm/` contains the LLD, BLAKE3, regular expression and other LLVM Support
  notices, together with the C++ runtime notices for the target platform.
- `runtimes/` contains zlib-ng and Zstandard, libxml2 from LLVM 22, mimalloc
  on Linux and macOS, and the musl or MinGW-w64 notices where applicable.
- LLVM builds using liblzma include its text in `runtimes/xz.txt`.
