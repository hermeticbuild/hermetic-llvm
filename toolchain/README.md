# Toolchain definition

Toolchains are defined as a composition of canonical argument groups, each representing a stable semantic aspect of the toolchain:
- Linker choice.
- Sysroot.
- Resource directory.
- Default startfiles.
- Hermetic compile and link flags.
- Deterministic compile and link flags.
- Default compile and link flags.
- Default libs.
- Sanitizers.

Each group has a stable meaning across all platforms and targets, even if its concrete flags differ or the group is empty.

Groups are defined at the level of the most constrained targets, so that more feature-rich or hosted environments compose or extend existing groups rather than redefining their semantics. For example, default_libs may be empty for freestanding or embedded targets, while being non-empty for hosted environments.

### Package structure

**//toolchain:BUILD.bazel**:
- Owns complete rules_cc argument-list ordering and composition.
- Exposes the public `toolchain_args` target consumed by `cc_toolchain`.
- Selects between complete generic and Windows compositions at the target-OS
  boundary.
- References named semantic implementations; it contains no raw flags or
  action bindings.

`windows_toolchain_args` is intentionally a complete composition rather than a
late platform-specific delta. Its semantic slots may use generic
implementations unchanged or select Windows, clang-cl, COFF, MSVC ABI, CRT, and
SDK implementations as appropriate. This explicit duplication is temporary
while those semantics are normalized. `platform_specific_args` remains only as
a legacy holder for generic platform behavior that has not yet been decomposed;
it is not the Windows extension point.

**//toolchain/args:BUILD.bazel**:
- Defines generic argument implementations and reusable compiler-personality
  implementations.
- Groups may be empty, but their semantic meaning must remain stable.
- Does not own complete toolchain ordering.

This package provides generic and personality-specific semantic pieces for the
top-level compositions.

**//toolchain/args/\<platform\>:BUILD.bazel**:
- Defines named semantic overrides for one target OS/platform family.
- May select peer implementations at the next platform-local level—such as a
  Windows target ABI/environment or an intentional empty implementation.
- Does not define the complete rules_cc argument list or its ordering.

For example, `//toolchain/args/windows:unwindlib` selects the applicable
Windows implementation of that one semantic. `//toolchain:windows_toolchain_args`
composes it in the complete Windows toolchain.

**//toolchain/args/\<platform\>/\<variant\>:BUILD.bazel**:
- Defines semantic implementations scoped to one selected platform variant.
- May select dimensions that further specialize that scope, such as CRT
  family or linkage, CPU, SDK version, or runtime build stage.
- Owns the concrete flags, action bindings, inputs, and data for that scoped
  implementation.

Selection follows the package hierarchy: a package may refine dimensions below
its declared scope, but it must not route upward to a broader target OS or
sideways between peer variants. For example, `//toolchain/args/windows` selects
MinGW versus MSVC implementations, while the selected variant may refine its
own CRT choice. Compiler personality and execution platform remain separate
axes rather than deeper platform variants.

Compiler personality is a separate axis from target OS, object format, ABI,
CRT, SDK/runtime family, C++ runtime, and execution platform. Reusable clang-cl
grammar stays in compiler-personality argument and feature layers. A supported
Windows composition explicitly combines that grammar with its COFF and MSVC
target semantics.

**//toolchain/runtimes:BUILD.bazel** follows the same ownership rule for staged
runtime toolchains: its public `toolchain_args` selects complete generic or
Windows runtime compositions, while concrete runtime compiler/linker semantics
remain in argument implementation packages.

### Linux runtime linking

Prefer giving Clang the target files and search paths it expects from an
upstream installation. Keep those files in the sandbox and let the driver
decide when to use them. For instance, an early explicit `-lc` can steal
symbols from a user's later library and survives `-nodefaultlibs`.

Clang selects startup files, math, compiler-rt and libc. The complete
toolchain uses `-nostdlib++` and `--unwindlib=none` because rules_cc passes
the selected C++ and unwind artifacts explicitly. Disabling
`static_link_cpp_runtimes` omits both sets of artifacts in either linkage
mode. The narrower `nostdlibxx` setting keeps the unwinder.

The Linux libc search directory supplies `dl`, `pthread` and `rt`, including
empty compatibility archives where libc provides the APIs. This satisfies
the upstream checks for [libunwind](https://github.com/llvm/llvm-project/blob/llvmorg-23.1.6/libunwind/CMakeLists.txt#L348-L355),
[libc++abi](https://github.com/llvm/llvm-project/blob/llvmorg-23.1.6/libcxxabi/CMakeLists.txt#L475-L479)
and [libc++](https://github.com/llvm/llvm-project/blob/llvmorg-23.1.6/libcxx/CMakeLists.txt#L600-L607).
We enable their private `#pragma comment(lib, ...)` guards when building
the runtimes. LLD reads the resulting ELF `.deplibs` entries when it extracts
an archive member. Shared runtimes resolve their dependencies at their own link.

For example, on glibc 2.17 an application calling `dlopen` needs `-ldl`
even if the link includes an unused `libunwind.a` or uses `libunwind.so`.
Extracting `libunwind.cpp.o` from the archive requests both `dl` and
`pthread`. Driver options such as `-nodefaultlibs` still allow requests
from explicitly linked objects.

### FatLTO on Linux

The complete Linux toolchain supports [LLVM FatLTO](https://llvm.org/docs/FatLTO.html).
Use a common configuration for the targets that share objects. For example,
add the following to your project's `.bazelrc`.

```bazelrc
build:fat -c opt --features=fat_lto_objects
test:fat --build_tests_only
```

Run `bazel test --config=fat //...` and `bazel build --config=fat //:app`.
You can also build tests and releases together. Use Bazel's `features`
attribute to choose the final links.

| Setting | Effect |
| --- | --- |
| `--features=fat_lto_objects` | Clang compiles C and C++ with `-flto=full -ffat-lto-objects`. Bazel handles the results as ordinary objects and archives. |
| `features = ["fat_lto_link"]` on a `cc_binary` or `cc_shared_library` | With fat objects enabled, Clang passes the full LTO and fat object options to LLD. LLD reads `.llvm.lto` and optimizes across translation units in that link. |
| `cc_test` or an unmarked link | LLD uses machine code. This includes the separate shared library that `dynamic_link_test_srcs` creates for a test's sources. |

Keep `fat_lto_link` off the command line to avoid optimizing every helper
binary and shared library. A marked binary needed as test data still gets
its release link. Mark a separately shipped shared library on its own target.
LTO cannot cross an already linked shared library boundary. Use `linkstatic = True`
to include your libraries directly in a binary's link.

Target features apply locally. To limit the extra compile cost, you can put
`features = ["-fat_lto_objects"]` on tests or test-only libraries. Their
dependencies still use the common configuration. If you enable FatLTO
selectively, set `fat_lto_objects` on the libraries you want to optimize
and on the final target itself, even if it has no sources. For example, a
`cc_shared_library` in a separate package needs
`features = ["fat_lto_objects", "fat_lto_link"]` when neither feature is
enabled globally. Native-only inputs remain valid but cannot participate
in cross-file optimization.

Keep Bazel's `thin_lto` feature in a separate configuration. It takes precedence
and schedules its own indexing and backend actions. This repository's
`--config=release` uses that pipeline to build LLVM itself. CFI retains
its required LTO pipeline, including for tests. ASan, DFSan, MSan and TSan
also keep their usual compile and link flags because FatLTO can cause
[duplicate sanitizer instrumentation](https://github.com/llvm/llvm-project/issues/159629).

#### Optional mold test links

The bundled LLD supports both link modes. To benchmark
[mold 3.1.0](https://github.com/rui314/mold/releases/tag/v3.1.0) on native
test links, pin the executable for your **execution platform**. This
`MODULE.bazel` example assumes x86-64 Linux workers with glibc and libgcc_s.

```starlark
http_archive = use_repo_rule("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive")

http_archive(
    name = "mold",
    build_file_content = 'exports_files(["bin/mold"])',
    sha256 = "9254744b9abdc64614d3a1fdd9b651344f5e41d2519e1a17dc41ff65a37bd76d",
    strip_prefix = "mold-3.1.0-x86_64-linux",
    urls = ["https://github.com/rui314/mold/releases/download/v3.1.0/mold-3.1.0-x86_64-linux.tar.gz"],
)
```

Keep tests that rely on ELF `.deplibs` records on LLD. For example, static
libunwind on glibc 2.17 uses these records to request libdl and libpthread.
mold 3.1.0 skips them, which can leave `dladdr` and `pthread_rwlock_*`
unresolved. For other tests, add these attributes to the selected `cc_test`
rules or your test macro.

```starlark
additional_linker_inputs = ["@mold//:bin/mold"],
linkopts = [
    "--ld-path=$(execpath @mold//:bin/mold)",
    "-Wl,--no-fat-lto-objects",
],
```

This declares the linker as a sandbox input and keeps release links on LLD.
[mold's ELF LTO implementation](https://github.com/rui314/mold/blob/v3.1.0/elf/lto.rs)
requires a matching LLVMgold plugin to optimize bitcode. The minimal LLVM
toolchain does not ship that plugin.

### WASI semantic routing

`//constraints/wasi:variant` selects the coherent WASI profile: `p1` (the
default), `p1_threads`, `p2`, or `p3`. The setting covers both API generation
and the threaded P1 profile; it is not an independent threading setting.

The complete composition selects `//toolchain:linker` by target OS. WASI then
selects ordinary LLD or `//toolchain/args/wasi/components:linker`; the generic
argument package does not select WASI variants. Staged runtime compositions
retain their own `linker` slot using LLD for intermediate links.

`wasi_hosted_c_toolchain_args` composes WASI's
`libc_headers_include_search_paths` implementation for complete applications and
`stage1_hosted`, following the existing platform-specific hosted-C composition.
There is no WASI-only global libc-header slot. Stage 0 builds wasi-libc with its
own explicit header dependencies; it does not obtain them from the hosted group.
Public WASI libc headers use Clang's internal system include category, after
user system paths and compiler resource headers, before user `-idirafter`
paths. This preserves compiler wrappers such as `limits.h` and their
`include_next` lookup into libc. Explicit libc paths retain the existing
behavior under `-nostdinc` and `-nostdlibinc`; those flags do not suppress them.

`default_startfiles` owns CRT lookup and `default_libs` owns library lookup.
WASI uses the shared `crt_search_directory` implementation and
`//runtimes:crt_objects_directory` selection for its separate CRT directory.
The library search directory contains archives only. Clang still selects the
command or reactor startup object; CRT generation and component metadata remain
owned by wasi-libc's build.

The staged composition consumes `//toolchain:thread_model` and
`//toolchain:target_features`. These select WASI profile implementations and are
empty for other target OSes. Pthread mode and local-exec TLS remain part of the
WASI thread-model implementation; `-matomics` belongs to target features.
Complete applications retain their driver-selected behavior without these
explicit runtime flags. Libc source-language requirements such as `-fdefer-ts`
and their compiler-version restrictions belong to the libc build.

The `components` package is a shared implementation for P2/P3, not another
selectable ABI. Its linker tool map is selected in the target configuration,
before the execution transition. The map binds `wasm-component-ld` to the same
explicit execution OS/CPU as Clang and `wasm-ld`, for prebuilt and source-built
toolchains. The selected link tool declares both executables and supplies
`COMPILER_PATH`; the semantic argument group supplies `-fuse-ld=ld`. P1 and
non-WASI tool maps do not acquire the component linker. The separate CRT metadata
action uses `wasm-tools` through `run_binary.tool`, whose execution transition
lets a `native_binary` select the executable for that action's OS/CPU.
Other platforms retain their existing compositions while their remaining
legacy semantic groups are normalized separately.

TODO(cerisier): Support macOS specific flags (objc and frameworks). Still needed ?

# Other Resources

https://github.com/bazelbuild/rules_cc/blob/main/docs/toolchain_api.md
https://github.com/CACI-International/cpp-toolchain/blob/74efb5bc636f48db86652f0cfdb7d46af100e51f/bazel/toolchain.bzl#L31
https://github.com/cortecs-lang/cortecs-cc-toolchain/blob/78792fba9eec75bfac14a0cd20cb0e4973175871/sysroot/alpine/BUILD
https://github.com/lukasoyen/bazel_linux_packages/blob/c50a9bf22122a507d2bb5e348231413a05e6d90f/e2e/toolchains/gcc/BUILD.bazel
https://github.com/lowRISC/opentitan/blob/6d29bb86581892c43d3dea8856b275dc3a40c575/toolchain/README.md
https://cs.opensource.google/pigweed/pigweed/+/main:pw_toolchain/cc/args/BUILD.bazel
https://github.com/envoyproxy/envoy/blob/main/bazel/rbe/toolchains/configs/linux/clang/cc/cc_toolchain_config.bzl
