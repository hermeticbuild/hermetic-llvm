# Runtime and library notices

Each file starts with the upstream license or runtime notice. Additional source
notices are copied verbatim, with identical credits included once. Paths below
are relative to the indicated source archive.

| File | Source | Notices |
| --- | --- | --- |
| [musl.txt](musl.txt) | [musl 1.2.6](https://musl.libc.org/releases/musl-1.2.6.tar.gz) | `COPYRIGHT`, `src/stdlib/qsort.c`, `src/regex/regcomp.c`, and credits in `src/{complex,crypt,math,misc,setjmp,string,thread}`. |
| [mingw.txt](mingw.txt) | [MinGW-w64 v14.0.0](https://github.com/mingw-w64/mingw-w64/tree/v14.0.0) | `COPYING.MinGW-w64-runtime/COPYING.MinGW-w64-runtime.txt`, `COPYING`, `DISCLAIMER`, `DISCLAIMER.PD` and `mingw-w64-libraries/winpthreads/COPYING`. |
| [zlib-ng.txt](zlib-ng.txt) | [zlib-ng 2.3.3](https://github.com/zlib-ng/zlib-ng/tree/2.3.3) | `LICENSE.md` and copyright lines from the compatibility library's root and `arch/generic` sources. |
| [zstd.txt](zstd.txt) | [Zstandard v1.5.7](https://github.com/facebook/zstd/tree/v1.5.7) | BSD option in `LICENSE`, plus `lib/common/xxhash.h`, `lib/common/threading.c` and `lib/dictBuilder/divsufsort.c`. |
| [xz.txt](xz.txt) | [XZ 5.4.5](https://github.com/tukaani-project/xz/tree/v5.4.5) | `COPYING` for liblzma used by libarchive and LLVM 24. |
| [libxml2.txt](libxml2.txt) | [libxml2 2.15.3](https://download.gnome.org/sources/libxml2/2.15/libxml2-2.15.3.tar.xz) | `Copyright`, `dict.c`, `list.c` and `timsort.h`. |
| [mimalloc.txt](mimalloc.txt) | [mimalloc v3.5.3](https://github.com/microsoft/mimalloc/tree/d4881d338125e1cb7c47ba4cfb398d6f7c0c8d45) | `LICENSE` and copyright lines from `include/`, `src/` and the Unix and macOS implementations under `src/prim/`. |
| [zstd-fdo.txt](zstd-fdo.txt) | [Zstandard v1.5.2](https://github.com/facebook/zstd/tree/v1.5.2) | BSD option in `LICENSE` and `programs/util.c` for the [bootstrap patch](../../../toolchain/bootstrap/zstd-fdo-wasi-chown.patch). |

The [musl](../../../runtimes/musl/extension/musl.bzl) and
[MinGW-w64](../../../runtimes/mingw/extension/mingw.bzl) extensions pin
the runtime archives. [MODULE.bazel](../../../MODULE.bazel) pins the bootstrap
Zstandard archive and the Bazel modules. Their source archives are identified
by the registry metadata in [MODULE.bazel.lock](../../../MODULE.bazel.lock).

The musl math credits include `src/math/fmal.c`, `__rem_pio2_large.c`,
`__rem_pio2l.c`, `pow.c` and `log10.c`. Zig 0.14.0's `compiler_rt` ports
of FMA and argument reduction cite musl without specifying a revision.

The MinGW-w64 file includes the CRT notices from
`mingw-w64-crt/{gdtoa,math,misc,stdio}`, including `gdtoa/strtodnrp.c`.
The winpthreads credits come from `include/pthread.h`, `include/pthread_signal.h`
and `src/{misc,mutex,spinlock,libgcc/dll_math}.c` under
`mingw-w64-libraries/winpthreads`. The final dates come from the five
[local patches](../../../runtimes/mingw/patches).
