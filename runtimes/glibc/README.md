# GNU C Library (glibc) Support

#TODO(cerisier): Describe how compiling against any version of the glibc works here.

## Glibc stubs

The file `libc/glibc/abilist` is a Zig-specific binary blob that defines the supported
glibc versions and the set of symbols each version must define. 
See https://github.com/ziglang/glibc-abi-tool for the tooling to generate this blob.
The `glibc-stubs-generator` project uses this file to generate version-specific
stub libraries on demand.

The generated stub library is used for compile-time linking, with the expectation
that at run-time the real glibc library will provide the actual symbol implementations.

## Linker inputs

Keep the order from [glibc's Makerules](https://github.com/bminor/glibc/blob/glibc-2.34/Makerules#L1050-L1069).
The linker searches `libc.so.6`, then `libc_nonshared.a`, then the target
loader under `AS_NEEDED`. Names resolve within the sandbox so the script
doesn't embed the machine's installation paths.

Before glibc 2.34, [links with toolchain runtimes](../../toolchain/README.md#linux-runtime-linking)
use a private copy of this script that searches `libpthread.so.0` and
`libdl.so.2` last under `AS_NEEDED`. Searching them first can bind `open` or
`close` to pthread and add an unnecessary runtime dependency.

[glibc 2.34 merged pthread and dl into libc](https://sourceware.org/pipermail/libc-announce/2021/000032.html).
Like upstream, we provide empty archives for `-lpthread` and `-ldl`. The stub
generator omits older versions of the merged symbols from `libc.so.6`.
We add the 2.33 versions as weak, non-default definitions. This preserves
libc's own definitions and lets old objects link without exposing obsolete
APIs such as [pthread_yield](https://github.com/bminor/glibc/blob/glibc-2.34/nptl/pthread_yield.c)
to new calls. We retain the versioned DSOs for consumers that name them
directly.

## Notes

When supporting new versions of the glibc, here are the steps required:
1. Regenerate the `abilist` file as described in https://github.com/ziglang/glibc-abi-tool
3. Ensure that headers for that version of the glibc is available in https://github.com/cerisier/glibc-headers
4. Ensure that that the kernel headers associated with that version of the glibc is
   available in https://github.com/cerisier/kernel-headers
5. Add the version in the various files that list glibc versions.
6. Ensure that files under `//third-party/libc/glibc` are still valid for this
   new version. 
