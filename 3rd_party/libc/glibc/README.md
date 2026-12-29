# GNU C Library ("glibc") Edits

The five source files match the upstream versions below byte for byte.
See [NOTICE](NOTICE), [COPYING.LIB](COPYING.LIB), [LICENSE](LICENSE) and
the individual source headers.

## `csu/abi-note-2.31.S`

`csu/abi-note-2.31.S` is a copy of `csu/abi-note.S` from the glibc
2.31 release.

Starting in version 2.32, this file was rewritten in C (`abi-note.c`) and began
including many headers that are difficult to handle in Bazel.

Since the behavior of the new C version is identical to the original assembly
file, we chose to keep using the 2.31 version for simplicity.

## `csu/elf-init-2.31.c`

`csu/elf-init-2.31.c` is a copy of `csu/elf-init.c` from the glibc
2.31 release.

In glibc versions 2.32 and 2.33, support for `_init` 
and `_fini` became mandatory and could no longer be disabled with compile-time 
flags.

Before 2.32, these functions could be excluded by defining `-DNO_INITFINI`.
Starting with 2.32, this was replaced with an internal `#define ELF_INITFINI`
in a header file, which could not be overridden.

In version 2.34, `_init` and `_fini` were removed entirely.

We use the version from 2.31 because it still allows opting out of `_init` and `_fini`.

## Files imported through Zig

These three files match [Zig 0.14.1](https://github.com/ziglang/zig/tree/0.14.1/lib/libc/glibc)
under `lib/libc/glibc`. Zig replaced some glibc header includes with inline
definitions, which simplifies building these files with Bazel.

| Local file | Zig source |
| --- | --- |
| `nptl/pthread_atfork.c` | `sysdeps/pthread/pthread_atfork.c` |
| `stdlib/atexit.c` | `stdlib/atexit.c` |
| `stdlib/at_quick_exit.c` | `stdlib/at_quick_exit.c` |

# Notes

Those files will be monitored everytime a new version of the glibc is supported
to ensure that they can be used for all versions, otherwise we will branch as
needed.
