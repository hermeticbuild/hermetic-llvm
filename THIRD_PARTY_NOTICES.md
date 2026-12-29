# Third-party notices

The [MIT license](LICENSE) covers hermetic-llvm. The notices below cover
third-party material in this tree, including source excerpts in patches.
The [LLVM](3rd_party/licenses/llvm/README.md),
[runtime](3rd_party/licenses/runtimes/README.md) and
[extras](3rd_party/licenses/extras/README.md) indexes give the upstream
revisions and local texts for the packaged components.

## LLVM Project

The patches in `3rd_party/llvm-project/<major>.x/patches/` use paths relative
to llvm-project. Bazel overlay paths start at `utils/bazel/llvm-project-overlay/`
upstream. [extensions/llvm.bzl](extensions/llvm.bzl) records the upstream
changes, local edits and application order. The [LLVM license with exceptions](3rd_party/licenses/llvm/llvm.txt)
covers the project, including Flang, Flang-RT, MLIR and the Bazel overlay.
Component notices include the additional credits for
[Clang, clang-tools-extra and libc](3rd_party/licenses/llvm/clang.txt),
[LLD](3rd_party/licenses/llvm/lld.txt), [compiler-rt](3rd_party/licenses/llvm/compiler-rt.txt),
[libc++](3rd_party/licenses/llvm/libcxx.txt) and [libunwind](3rd_party/licenses/llvm/libunwind.txt).

- In 21.x and 22.x, `windows_link_and_genrule.patch` adapts David Zbarsky's
  LLVM change #171761 (`3e341320b36c`). The AVX2, AVX512, SSE2 and SSE4.1 assembly in
  `llvm/lib/Support/BLAKE3/` carries the [BLAKE3 notice](3rd_party/licenses/llvm/blake3.txt)
  of Jack O'Connor and Samuel Neves.
- In 22.x, 23.x and 24.x, `clangd-multicall.patch` adapts Andrés Villegas's
  changes to `clang-tools-extra/clangd/tool/`. The diagnostic refactor
  introduced `Check.h` (LLVM #75867, `75c8037b6b77`) and the option parser
  introduced `Opts.td` (LLVM #76767, `69eacf843dc5`). The local patches
  adapt both files, add `Options.cpp` and `Options.h`, and update the
  clangd and clang-tidy Bazel targets and `llvm/driver.bzl` for multicall.
  David Zbarsky introduced the 22.x patch in `44964fcf` and adapted it for
  23.x in `2c51d23c`. Corentin Kerisit adapted it for 24.x in `5c09d09d`.

## GCC and libstdc++

The [GCC patches](3rd_party/gcc/patches/) target GCC's `libstdc++-v3/`.
The Free Software Foundation's libstdc++ source headers
specify [GPL-3.0-or-later](3rd_party/licenses/sources/COPYING3) with the
[GCC Runtime Library Exception 3.1](3rd_party/licenses/sources/COPYING.RUNTIME).
Both texts come from GCC 15.2.0. The source versions below identify the
examples used for comparison.

- The three `libstdcxx-cow-string-inst.patch` files copy
  `src/c++17/string-inst.cc` to `cow-string-inst.inc` and remove two
  `noexcept` specifiers. They redirect `cow-string-inst.cc` to that copy.
  The 9.1–9.2, 9.3–9.5 and 10.x patches match GCC 9.2.0, 9.5.0 and 10.2.0
  respectively, apart from those edits. The copies retain the FSF notices.
- The filesystem patches adjust directory namespaces in `src/filesystem/dir.cc`,
  `src/filesystem/std-dir.cc` and `src/c++17/fs_dir.cc`, and change exception
  specifications in `fs_dir.cc`, `src/c++17/fs_path.cc` and
  `include/experimental/bits/fs_path.h`. The GCC 10 patch for
  `src/c++17/memory_resource.cc` removes `__constinit`.
- GCC 9's `include/pstl/pstl_config.h` uses the
  [LLVM license with exceptions](3rd_party/licenses/llvm/llvm.txt).
  `9.x/libstdcxx-pstl-disable-parallel-policies.patch` defaults parallel
  policies to off.

The [Bazel ports](3rd_party/gcc/libstdcxx/) adapt GCC's build recipes and
configure checks. GCC 15.2.0 supplies the following source notices.

| Local files | GCC source and terms |
| --- | --- |
| `libstdcxx_cxxconfig_header.bzl`, `libstdcxx_gthr_headers.bzl`, `libstdcxx_largefile_config_header.bzl` | Header generation from [libstdc++-v3/include/Makefile.am](3rd_party/licenses/sources/gcc-include.txt), FSF 2001–2025, GPL-3.0-or-later. |
| `libstdcxx_symbols_version_script.bzl` | Version map recipe from [libstdc++-v3/src/Makefile.am](3rd_party/licenses/sources/gcc-src.txt), FSF 1997–2025, GPL-3.0-or-later. |
| `gcc_config_checks.bzl` | `am_iconv()` adapts [config/iconv.m4](3rd_party/licenses/sources/gcc-iconv.txt) under the FSF's notice-preserving permission. |

The Makefile headers contain no runtime exception. The other configure
ports follow `libstdc++-v3/configure.ac`, `acinclude.m4`, `crossconfig.m4`,
`linkage.m4` and `configure.host` (`target_config.bzl`), plus GCC's
`config/{tls,unwind_ipinfo,futex,no-executables}.m4` (`gcc_config_checks.bzl`).
These configure files have no separate file-level grant in GCC 15.2.0.

## C libraries and Zstandard

- [glibc](3rd_party/libc/glibc/README.md) lists the two direct glibc 2.31
  copies and three Zig 0.14.1 adaptations. See [LGPL](3rd_party/libc/glibc/COPYING.LIB)
  and [Zig's MIT license](3rd_party/libc/glibc/LICENSE). The
  `headers-2.17-clang-gnu-inline.patch` backports glibc `602f80ec8b96`
  from `misc/sys/cdefs.h` to `include/sys/cdefs.h` with comment corrections
  (FSF, LGPL-2.1-or-later). The other patches supply `config.h`, ABI constants
  and glibc 2.41 module IDs. `runtimes/glibc/abilists` contains generated
  ABI data in Zig's glibc-abi-tool format, updated through glibc 2.44 in
  `dd404c37`.
- [musl patches](3rd_party/libc/musl/patches/) reproduce the upstream 1.2.6
  fixes for `src/regex/regcomp.c`, `src/stdlib/qsort.c` and
  `src/locale/{gb18030utf.h,iconv.c}`. The [musl notices](3rd_party/licenses/runtimes/musl.txt)
  include Ville Laurikari's TRE and Lynn Ochs's qsort terms.
- [MinGW-w64 patches](runtimes/mingw/patches/) adjust CRT alias warnings,
  a definition guard and math declarations. The [MinGW-w64 notices](3rd_party/licenses/runtimes/mingw.txt)
  include both disclaimers, the default ZPL 2.1 terms and David M. Gay's
  and Lucent's gdtoa notice for `mingw-w64-crt/gdtoa/strtodnrp.c` in 0003.
- [zstd-fdo-wasi-chown.patch](toolchain/bootstrap/zstd-fdo-wasi-chown.patch)
  skips `chown` on WASI in Zstandard 1.5.2 `programs/util.c`. The
  [BSD option and credits](3rd_party/licenses/runtimes/zstd-fdo.txt)
  cover the excerpt by Przemyslaw Skibinski, Yann Collet and Facebook, Inc.

## Bazel rules and libarchive

The following Bazel material uses [Apache 2.0](3rd_party/licenses/sources/Apache-2.0.txt),
copied from rules_cc 0.2.25 `LICENSE`.

- `toolchain/features/wasm/BUILD.bazel` adapts rules_cc 0.2.25
  `cc/toolchains/args/thin_lto/BUILD` for native wasm-ld indexing on wasm32
  and wasm64. `toolchain/features/legacy/BUILD.bazel` adapts
  `cc/toolchains/args/BUILD` and the `soname_flags`, `compiler_input_flags`
  and `include_flags` packages at rules_cc `541eda5d72e9`. Local changes
  include separate clang-cl feature lists, platform-specific sonames,
  the `--save_temps` fix from rules_cc #1009 and exclusion of module codegen
  from include flags.
- `toolchain/features/runtime_library_search_directories/BUILD.bazel`
  follows rules_cc `cc/toolchains/args/runtime_library_search_directories/BUILD`
  at `640996472ed3`. The local workaround uses `$ORIGIN` or `@loader_path`
  for tests with static C++ runtimes (`3be747ae`, `cd3fa418`).
  The rules_cc [authors](https://github.com/bazelbuild/rules_cc/blob/541eda5d72e9b5f18e6a24e8d14975afcd865717/AUTHORS)
  include Google Inc.
- `3rd_party/rules_swift/0001-allow-disabling-autoconfiguration.patch`
  adds an opt-out to rules_swift 3.4.2 `swift/internal/swift_autoconfiguration.bzl`.
  [Copyright 2019 The Bazel Authors](3rd_party/licenses/sources/rules-swift.txt).
- The [libarchive patches](3rd_party/libarchive/) change the Bazel Central
  Registry overlay for `libarchive/3.8.1.bcr.2` to enable XAR and PBZX and
  adjust MinGW types. Patch 0002 also adds the filter to libarchive 3.8.1
  itself. See [libarchive's terms](3rd_party/licenses/extras/libarchive.txt),
  [C source credits](3rd_party/licenses/extras/libarchive-notices.txt),
  [archive_read_filter.3](3rd_party/licenses/sources/libarchive-manual.txt)
  and [Trevor Drake's Android.mk](3rd_party/licenses/sources/libarchive-android.txt).
  The [PBZX filter notice](3rd_party/licenses/extras/libarchive-pbzx.txt)
  gives 2026 without naming a holder. Corentin Kerisit introduced the patch
  in `3e39b429`.

## Checkout examples and tests

The source archive excludes `e2e/` and `tests/`.

- `e2e/rules_rust/` and `e2e/rules_rs/` adapt rules_rust 0.59.0
  `examples/cross_compile/`. Each keeps its own `LICENSE.txt`, attribution
  in the adapted README and module, and the original `src/main.rs`.
  Their `libmagic_sh_script.patch` files adapt the Bazel Central Registry
  `libmagic/5.46.bcr.4` overlay for `sh_script` under Apache 2.0.
- `e2e/rules_foreign_cc/pfm.BUILD.bazel` carries the
  [LLVM license with exceptions](3rd_party/licenses/llvm/llvm.txt).
- `tests/wasm/gazelle_pure.patch` adds a pure Go transition to Gazelle
  0.47.0 `internal/gazelle_binary.bzl` (Copyright 2018 The Bazel Authors,
  Apache 2.0). `tests/wasm/go_compiler_flags.patch` adapts Go
  `99d7121934a9` with an additional `-nostdlib++` flag. See the
  [Go license](3rd_party/licenses/sources/go.txt) and the separate
  [Inferno-derived notice](3rd_party/licenses/sources/go-lib.txt) in
  `src/cmd/link/internal/ld/lib.go`.
