# Extras notices

The two stub generators and the libraries linked into `pkgutil` use the
following notices on both x86-64 and AArch64. Paths are relative to this
directory. Versions below follow `MODULE.bazel`, `MODULE.bazel.lock` and
`zig_index.json`. The host distinctions follow the extras build at
`0399de2c959ef6d3d005e74c6197863f9b35be34`.

## Stub generators

| Notice | Upstream source |
| --- | --- |
| [glibc-stubs-generator.txt](glibc-stubs-generator.txt) | `cerisier/glibc-stubs-generator` at `efa413331bbe6dfa89d152273a1df3279b111f45`, `LICENSE`. Its `main.zig` credits Zig's `src/glibc.zig` at `e62352611faf3056b989cc1edaa4aedaa74f326e`. |
| [libstdcxx-stubs-generator.txt](libstdcxx-stubs-generator.txt) | `cerisier/libstdcxx-stubs-generator` at `ed896a140ef8466140c3bcfd066e710a80a41ebe`, `LICENSE`. |
| [zig.txt](zig.txt) | Zig 0.14.0 `LICENSE` for the standard library and compiler runtime. The original `glibc.zig` revision has the same license file. |
| [wyhash.txt](wyhash.txt) | `wangyi-fudan/wyhash` at `77e50f267fbc7b8e2d09f2d455219adb70ad4749`, `LICENSE`. Zig's `lib/std/hash/wyhash.zig` cites its test vectors. |
| [zig-compiler-rt.txt](zig-compiler-rt.txt) | LLVM `compiler-rt/LICENSE.TXT` at `2ffb1b0413efa9a24eb3c49e710e36f92e2cb50b` and `llvmorg-8.0.0`. Both files give the same MIT and University of Illinois terms. |
| [LLVM](../llvm/llvm.txt) | Apache 2.0 with LLVM exceptions for the other compiler-rt ports. |
| [musl](../runtimes/musl.txt) | musl copyright and math notices for the Zig ports, including `fma.zig` and `rem_pio2*.zig`. The ports cite individual musl sources without a revision. The notices use musl 1.2.6. |

Zig's `lib/compiler_rt/mulf3.zig` and `modti3.zig` cite the older LLVM
revision. `powiXf2.zig` and `emutls.zig` cite the LLVM 8 release branch.
`addf3.zig` cites `02d85149a05cb1f6dc49f0ba7a2ceca53718ae17` and
`divdf3.zig` and `divsf3.zig` cite `d674d96bc56c0f377879d01c9d8dfdaaa7859cdb`.
These two revisions have the same `compiler-rt/LICENSE.TXT` as LLVM 23.1.2.

## Libraries used by pkgutil

| Notice | Upstream source |
| --- | --- |
| [libarchive.txt](libarchive.txt) | libarchive 3.8.1.bcr.2 `COPYING`. |
| [libarchive-notices.txt](libarchive-notices.txt) | Distinct copyright headers from the sources in the registry's `libarchive/BUILD.bazel` and the embedded notices listed below. |
| [libarchive-pbzx.txt](libarchive-pbzx.txt) | Header of `archive_read_support_filter_pbzx.c` in `3rd_party/libarchive/0002-feat-add-pbzx-read-filter.patch`, introduced at `3e39b429778ad8be53247be63920e88c7579386e`. The original notice gives the year 2026 without naming a holder. |
| [bzip2.txt](bzip2.txt) | bzip2 1.0.8.bcr.3 `LICENSE`. |
| [lz4.txt](lz4.txt) | LZ4 1.9.4 `lib/LICENSE` and the separate xxHash notice from `lib/xxhash.c`. |
| [xz.txt](../runtimes/xz.txt) | XZ 5.4.5.bcr.8 `COPYING` for liblzma. See `src/liblzma/check/sha256.c` for the public-domain SHA-256 credits. |
| [zlib.txt](zlib.txt) | zlib 1.3.1.bcr.8 `LICENSE`. |
| [zstd](../runtimes/zstd.txt) | Zstandard 1.5.7.bcr.1, including its own xxHash. |
| [libxml2](../runtimes/libxml2.txt) | libxml2 2.15.3, including dictionary, list and Timsort notices. |
| [Apache 2.0](../sources/Apache-2.0.txt) | Apache option for libarchive's BLAKE2 and, on Linux and Darwin, Mbed TLS. |

Within libarchive's `libarchive/` directory, the notices include the UC
Regents terms in `archive_entry.c`, `archive_read_support_filter_compress.c`
and `archive_write_add_filter_compress.c`, the NetBSD code in `archive_pack_dev`
and `archive_rb`, and the OpenBSD fallback in `archive_random.c` for non-Windows
hosts. They also cover `xxhash.c`, `archive_blake2*`, `archive_ppmd*`,
`archive_parse_date.c` and the XZ filters in `archive_read_support_format_7zip.c`.

## Host-specific libraries

- **Linux and Darwin** use [Mbed TLS](mbedtls.txt) 3.6.0.bcr.1. The notice
  includes the license choice from `LICENSE` and the credits from
  `library/sha512.c`. The shared Apache 2.0 text supplies the selected terms.
- **Linux** also uses [musl](../runtimes/musl.txt) 1.2.6 as its C runtime.
- **Windows** uses [MinGW-w64](../runtimes/mingw.txt) 14.0.0 and
  [libarchive's Windows notices](libarchive-windows.txt) from
  `archive_windows.c`, `archive_windows.h` and `archive_write_disk_windows.c`.
  These include the PostgreSQL and UC Regents terms for the error-code adapter.
- **Linux and Windows** use [LLVM](../llvm/llvm.txt) compiler-rt 23.1.2,
  including the Windows stack probes.
