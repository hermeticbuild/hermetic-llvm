# A Bazel-friendly fully hermetic LLVM cross-compilation toolchain

[![CI](https://github.com/hermeticbuild/hermetic-llvm/actions/workflows/ci.yaml/badge.svg)](https://github.com/hermeticbuild/hermetic-llvm/actions/workflows/ci.yaml)

> ⚠️ **Warning:** While this project is being used in production across numerous companies/projects, we are still building out some components and its behavior may change, especially around some of the configuration options (sanitizers, PIE and other link modes, etc.)

# Bazel-LLVM Ecosystem

1. **Hermetic cross-compiling `cc_toolchain`**
   We assemble LLVM with Bazeled runtimes/libc stacks to provide a zero-sysroot, hermetic C/C++ cross toolchain for many exec/target combinations (Linux glibc/musl, Windows MinGW/MSVC targets, macOS, wasm; more coming).
2. **Bazeled LLVM targets**
   We expose Bazel targets for LLVM binaries and libraries. Some come from the upstream `@llvm-project` Bazel overlay, and we also provide missing coverage with our own BUILD files, including `compiler-rt`, `libc++`, `libc++abi`, `libunwind`, and sanitizer runtimes.
3. **WIP crossenv package targets for outside-Bazel use**
   We expose Bazel targets that package the same toolchain pieces as portable artifacts, so the ecosystem can be leveraged outside Bazel too (work in progress).

# Hermetic Bazel `cc_toolchain`

## Quick Start

Add this to your `MODULE.bazel`:

```starlark
bazel_dep(name = "llvm", version = "0.7.3")

register_toolchains("@llvm//toolchain:all")
```

See https://github.com/hermeticbuild/hermetic-llvm/releases/latest

This registers the prebuilt toolchains for all supported platforms.
If you set `@llvm//toolchain:bootstrap_stage` to a source-built stage, also register
`@llvm//toolchain/bootstrap:all`.

This module sets bazel_compatibility to 7.7+ so it can be imported for constraints, but it is highly recommended to use Bazel 8.5+ for full functionality.

## Description

This toolchain brings a zero-sysroot, fully hermetic C/C++ cross-compilation flow to Bazel based on LLVM.

Cross-compilation works out of the box, including with sanitizers, and requires no additional configuration.  
Remote execution also works out of the box since the toolchain is fully hermetic.

### How does it work?

Cross-compilation usually requires two main components:

1. **A cross-compiler and cross-linker** capable of generating and linking binaries for the target platform.
2. **Target-specific headers and libraries** such as CRT files, libc (glibc, musl, etc.), C++ standard library, compiler runtimes, and optional components like sanitizers.

Usually, this is done by providing a sysroot per target platform.

This ecosystem simplifies the process by cross-compiling all target-specific components from source, then compiling/linking user programs against those components in Bazel.

## Advanced Usage

### Profile-guided optimization

Use `--fdo_instrument=<directory>` to build an instrumented binary. The
toolchain defaults to IR instrumentation. To collect frontend counters, run

```sh
bazel build --fdo_instrument=profiles --@llvm//config:fdo_instrumentation=frontend //:app
```

Running the binary writes raw profiles under `profiles/` relative to its working
directory. `LLVM_PROFILE_FILE` overrides the output location. All modes use
`--fdo_profile` for the optimized build.

`--@llvm//config:fdo_instrumentation` accepts `ir` (default), `frontend` and
`ir_temporal`. It only affects `--fdo_instrument`. Coverage and
`--cs_fdo_instrument` are independent.

#### Temporal profiling

Use `ir_temporal` to record the first call to each function alongside IR
execution counts. Run each startup workload separately and merge the raw
profiles with the matching LLVM release. On a compatible host, run

```sh
profiles="$(mktemp -d)"
LLVM_PROFILE_FILE="$profiles/%m-%p.profraw" bazel run -c opt \
    --fdo_instrument=profiles --@llvm//config:fdo_instrumentation=ir_temporal //:app
llvm-profdata merge "$profiles" -o startup.profdata
llvm-profdata show --temporal-profile-traces startup.profdata
```

Keep each run's raw files separate. LLVM cannot merge temporal profiles at
runtime. The workload wrappers below also accept this setting for ordinary
FDO training and expose the traces in the `fdo_profile` output group.

All instrumented code in the same image must agree on temporal profiling.
Mixing ordinary and temporal IR instrumentation can turn timestamps into
spurious counts. Rules that generate LLVM IR through this toolchain's Clang
compile actions inherit `-ftemporal-profile`. Other compilers must implement
the same mode when generating profiles. Their rules can read
`@llvm//config:fdo_instrumentation` through Skylib's `BuildSettingInfo`.

#### Link with an order file

On Linux and macOS, add `llvm_order_file` directly to the `deps` of the
binary or `cc_shared_library` whose functions you want to order. Each
link can choose its own file. Putting it on a reusable `cc_library`
propagates the order to downstream links.

```starlark
load("@llvm//rules/experimental:llvm_order_file.bzl", "llvm_order_file")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")

llvm_order_file(
    name = "layout",
    src = "startup.order",
)

cc_binary(
    name = "ordered",
    srcs = ["main.cc"],
    deps = [":layout"],
)
```

Build with `bazel build -c opt //:ordered`. List one linker symbol per
line in `startup.order`, using the spelling shown by `llvm-nm`, including
leading underscores on macOS. ELF needs separate function sections, which
this toolchain enables in `opt`. In other modes, compile the functions
with `-ffunction-sections`.

Supply one layout per link. The `src` can be a file or a target producing
one order file. Ordering alone requires neither compiler FDO nor a training
worker.

#### Derive a link order from a profile

The same indexed profile can guide compiler optimization, link order, or
both. Place `startup.profdata` in the `profiles` package and declare both
consumers in `profiles/BUILD.bazel`.

```starlark
load("@llvm//rules/experimental:llvm_profdata_order.bzl", "llvm_profdata_order")
load("@rules_cc//cc/toolchains:fdo_profile.bzl", "fdo_profile")

llvm_profdata_order(
    name = "startup_order",
    profile = "startup.profdata",
    visibility = ["//visibility:public"],
)

fdo_profile(
    name = "counts",
    profile = "startup.profdata",
    visibility = ["//visibility:public"],
)
```

Set `src = "//profiles:startup_order"` on `:layout` above.

```sh
# Inspect or export the generated .order file.
bazel build //profiles:startup_order

# Apply only the order.
bazel build -c opt //:ordered

# Use the same profile for compilation too.
bazel build -c opt --fdo_profile=//profiles:counts //:ordered
```

`llvm_profdata_order` runs `llvm-profdata order` on the execution platform.
It requires at least one usable temporal trace and adds the usual leading
underscore for macOS targets. Inlining and dead code elimination can remove
symbols from the final image. Check the surviving order with `llvm-nm -n`.

#### Train once for compiler counts and startup order

Use `llvm_fdo_profile` to build one indexed `.profdata` file independently
of the final binary. It selects and instruments `program` in `opt` mode,
runs each workload on a compatible worker and merges the results.
Set `instrumentation` to `ir`, `frontend` or `ir_temporal` for this program,
or omit it to inherit `--@llvm//config:fdo_instrumentation`.

Train an ordinary `:app` and attach the generated order to a separate
binary built from the same sources. This keeps training independent of
the order it produces. The example assumes the app starts and exits
successfully without arguments.

```starlark
load("@llvm//rules/experimental:llvm_fdo_binary.bzl", "llvm_fdo_binary")
load("@llvm//rules/experimental:llvm_fdo_profile.bzl", "llvm_fdo_profile")
load("@llvm//rules/experimental:llvm_order_file.bzl", "llvm_order_file")
load("@llvm//rules/experimental:llvm_profdata_order.bzl", "llvm_profdata_order")
load("@llvm//rules/experimental:llvm_workload.bzl", "llvm_workload")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")

cc_binary(
    name = "app",
    srcs = ["main.cc"],
)

llvm_workload(
    name = "startup",
)

llvm_fdo_profile(
    name = "training",
    program = ":app",
    instrumentation = "ir_temporal",
    workloads = [":startup"],
)

llvm_profdata_order(
    name = "release_order",
    profile = ":training",
)

llvm_order_file(
    name = "release_layout",
    src = ":release_order",
)

cc_binary(
    name = "ordered_app",
    srcs = ["main.cc"],
    deps = [":release_layout"],
)

llvm_fdo_binary(
    name = "release",
    target = ":ordered_app",
    profile = ":training",
)
```

```sh
# Collect counts and traces without building the optimized app.
bazel build //:training

# Use both in one build. Bazel will train the app if needed.
bazel build //:release
```

On Bazel 9+, use `base_profile` to run a second round after inlining.
Supply an indexed IR profile, including one with temporal traces. The
second round always uses IR instrumentation. Pass both files to the
[context-sensitive build](#context-sensitive-fdo-bazel-9). The link
still uses the order derived from the first round.

```starlark
llvm_fdo_profile(
    name = "contexts",
    program = ":app",
    base_profile = ":training",
    workloads = [":startup"],
)

llvm_fdo_binary(
    name = "release_cs",
    target = ":ordered_app",
    profile = ":training",
    cs_profile = ":contexts",
)
```

### Profile-guided optimization with workloads

Wrap an existing C++ binary and describe how to run it.
Building the wrapper instruments the binary, runs each workload, combines
the counts and rebuilds the binary in `opt` mode. The wrapper resolves
`select()` on `target` in `opt` mode for both builds. Training uses IR
counters by default and honors `--@llvm//config:fdo_instrumentation`.
Building the original target alone still skips training.

The examples were tested with Bazel 8.9 and 9.3. The runner relies on
target-matching toolchains, which require at least Bazel 8.2. MSVC targets
are unsupported because the staged profiling library has a different name
from the one clang-cl requests.

```starlark
load("@llvm//rules/experimental:llvm_fdo_binary.bzl", "llvm_fdo_binary")
load("@llvm//rules/experimental:llvm_workload.bzl", "llvm_workload")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")

cc_binary(
    name = "word_count",
    srcs = ["word_count.cc"],
)

llvm_workload(
    name = "large",
    data = ["large.txt"],
    args = ["$(execpath large.txt)"],
)

llvm_workload(
    name = "unicode",
    data = ["unicode.txt"],
    args = ["--utf8", "$(execpath unicode.txt)"],
    env = {"WORD_COUNT_THREADS": "1"},
)

llvm_fdo_binary(
    name = "word_count_optimized",
    target = ":word_count",
    workloads = [":large", ":unicode"],
)
```

```sh
bazel build //:word_count_optimized
bazel build //:word_count_optimized --output_groups=+fdo_profile
```

The second command also requests the indexed `.profdata` file. The executable
has the wrapper's name, which can change `argv[0]`. Supply run arguments
explicitly. For shared library lookup, see
[Packaging optimized Linux executables](#packaging-optimized-linux-executables).

* Each workload runs once per training round. Pass one argument per list item.
  A whole `$(execpath label)` argument resolves to a single file declared in
  `data`. There is no shell expansion. The collector sets `LLVM_PROFILE_FILE`.
  The program must exit successfully and flush its counters. Counts add
  across workloads, so choose representative inputs and check performance
  on separate data. Keep `%` out of the wrapper name and package path
  because LLVM interprets it in profile filenames.
* Training runs on an execution platform matching the target. Cross-compiling
  needs a compatible worker. To run workloads locally on a compatible host
  while compiling remotely, use `--strategy=FdoTrain=sandboxed`. The wrapper's
  `exec_properties`, `exec_compatible_with` and execution tags apply to both
  training and profile merging.
* The wrappers set `--fdo_profile` and, for training, `--fdo_instrument`. Leave profile
  generation, profile use and coverage flags unset on the command line.
  The program and its C++ dependencies must support native FDO. The wrapper
  may be `testonly`, but the program and workload inputs must be usable by
  the non-test C++ toolchain.

For a `cc_shared_library`, load `llvm_fdo_shared_library` from
`@llvm//rules/experimental:llvm_fdo_shared_library.bzl`.
When training, its `driver` must list the original library in `dynamic_deps` and
exercise it during training. Downstream binaries can then put the optimized
label in their own `dynamic_deps`. The library keeps its original linking
identity. This requires dynamic linking support, which excludes musl here.
To train separately, set `program` to the driver and `library` to the
original shared library on `llvm_fdo_profile`. Pass the resulting profile
to `llvm_fdo_shared_library` without a driver.
See the [executable and shared library example](e2e/rules_cc/fdo/BUILD.bazel).

#### Reuse an existing profile

Both wrappers accept `profile` in place of `workloads`. Supply an indexed LLVM
`.profdata` file or a non-test target that produces exactly one such file.
Omit `driver` for shared libraries.

```starlark
llvm_fdo_binary(
    name = "word_count_release",
    target = ":word_count",
    profile = "word_count.profdata",
)
```

The wrapper skips instrumentation, training and merging. A checked-in profile
lets you cross-compile without a worker that can run the target. Use a
profile representative of the target build. LLVM may discard counts for
functions whose control flow has changed. The `fdo_profile` output group
exposes the supplied file. A `filegroup` with `output_group = "fdo_profile"`
can also pass a training wrapper's profile to another target.

Separately built toolchain runtimes, startup objects and the implicit libc++
header module no longer inherit application FDO settings, including profiles
supplied on the command line. Instrumented programs still link the LLVM
profiling runtime.

#### Context-sensitive FDO (Bazel 9+)

Two callers can take opposite branches through the same function. After
inlining, Clang can optimize each copy using its own counts. Set
`context_sensitive = True` on either wrapper to run the same workloads
twice in one build. The first IR profile guides inlining. The second round
measures the inlined code. Leave the instrumentation mode at its default
(`ir`). For a shared library, the same driver runs in both rounds.

```starlark
llvm_fdo_binary(
    name = "word_count_trained",
    target = ":word_count",
    context_sensitive = True,
    workloads = [":large", ":unicode"],
)
```

```sh
bazel build //:word_count_trained --output_groups=+fdo_profile,+cs_fdo_profile
```

Each output group contains one indexed file. To reuse the pair, pass
`fdo_profile` as `profile` and `cs_fdo_profile` as `cs_profile`. Omit
`workloads`, `driver` and `context_sensitive`. Bazel merges the two inputs
for optimization. Supplying a single combined file through `profile` alone
leaves ThinLTO backends without the context-sensitive profile.

Both wrappers can reuse a profile pair under any instrumentation mode.
The base file must contain IR counts and may also contain temporal traces.
If you [generate the files](#train-once-for-compiler-counts-and-startup-order)
in the same build, `--@llvm//config:fdo_instrumentation` still applies to
any producer that inherits it.

```starlark
filegroup(
    name = "base_counts",
    srcs = [":word_count_trained"],
    output_group = "fdo_profile",
)

filegroup(
    name = "inlined_counts",
    srcs = [":word_count_trained"],
    output_group = "cs_fdo_profile",
)

llvm_fdo_binary(
    name = "word_count_release_cs",
    target = ":word_count",
    profile = ":base_counts",
    cs_profile = ":inlined_counts",
)
```

### Post-link optimization with BOLT

[BOLT](https://github.com/llvm/llvm-project/tree/main/bolt) reorders machine
code in a linked executable. Both rules support dynamically linked GNU/Linux
x86-64 and AArch64 programs, including when you supply an existing profile.
Keep the symbol table and enable `emit_relocs` on the target that owns the
link. Strip and package the result after BOLT runs.

```starlark
load("@llvm//rules/experimental:llvm_bolt_binary.bzl", "llvm_bolt_binary")
load("@llvm//rules/experimental:llvm_bolt_profile.bzl", "llvm_bolt_profile")
load("@llvm//rules/experimental:llvm_fdo_binary.bzl", "llvm_fdo_binary")
load("@llvm//rules/experimental:llvm_workload.bzl", "llvm_workload")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")

cc_binary(
    name = "app",
    srcs = ["main.cc"],
    features = ["emit_relocs"],
)

llvm_workload(
    name = "startup",
)

llvm_bolt_binary(
    name = "release",
    target = ":app",
    workloads = [":startup"],
)
```

Run `bazel build -c opt //:release`. Bazel instruments a copy of the linked
program for each workload, runs the copies on target-compatible workers
and merges their counts when needed. BOLT then rewrites the original
program using ExtTSP for basic blocks and CDSort for functions, without
huge page padding. BOLT rewrites only the executable.
Request `--output_groups=+bolt_profile` to also export the `.fdata` file.

Only the `BoltTrain` action adds shared library directories from the
program's runfiles to `LD_LIBRARY_PATH`. For the final executable, see
[Packaging optimized Linux executables](#packaging-optimized-linux-executables).

The program keeps its current build configuration. The tools build from
LLVM source on demand and can run on a different OS or CPU. Only workload
training needs Bazel 9+ and a worker that can run the target with
`/proc/self/exe` available. No hardware counters are needed.

#### Train separately or combine with compiler FDO

Use `llvm_bolt_profile` to build the profile independently. For example,
the following targets reuse the workload above after compiler FDO. In one
`bazel build -c opt //:release_fdo`, the workload runs once for compiler
counts and again for the layout of the final linked executable.

```starlark
llvm_fdo_binary(
    name = "app_fdo",
    target = ":app",
    workloads = [":startup"],
)

llvm_bolt_profile(
    name = "layout",
    program = ":app_fdo",
    workloads = [":startup"],
)

llvm_bolt_binary(
    name = "release_fdo",
    target = ":app_fdo",
    profile = ":layout",
)
```

Pass the same executable to both BOLT rules. A direct profile dependency
lets Bazel check the executable artifact during analysis. Changing the
compiler profile, ThinLTO settings or link order can change the layout.

To skip BOLT training, supply a matching file instead. Only the rewriter
is needed for this step.

```starlark
llvm_bolt_binary(
    name = "release_from_file",
    target = ":app",
    profile = "app.fdata",
)
```

An exported file loses the link to its original executable. You must
match the file to the exact linked image. BOLT rejects stale branch
offsets it detects, but it can ignore unknown functions. Compiler
`.profdata` files cannot be used as BOLT profiles.

### Packaging optimized Linux executables

`llvm_fdo_binary` and `llvm_bolt_binary` forward the program's runfiles and
run environment. The executable keeps the library search paths set at link
time. These can refer to `app.runfiles` even when the wrapper is named
`release`. As a result, `bazel run` or the top-level executable in an
unpacked archive can fail to find a library present in `release.runfiles`.

Package the final executable with the matching shared libraries from its
runfiles and any data the program needs. For example, the following
`linkopts` on the original `cc_binary` support an installation with
`bin/app` and `lib/libshared.so`.

```starlark
linkopts = ["-Wl,-rpath,$$ORIGIN/../lib"],
```

The loader resolves `$ORIGIN` relative to the installed executable's
directory. Test the unpacked program outside the Bazel output tree with
`LD_LIBRARY_PATH` unset.

### Suppressing the default C++ standard library

Two independent boolean build settings (Bazel 9+ only) follow Clang/GCC semantics:

- `--@llvm//config:nostdincxx`: omit default C++ standard-library headers,
  like `-nostdinc++`. Explicit header dependencies and include paths still work.
- `--@llvm//config:nostdlibxx`: omit implicit C++ standard-library linkage,
  like `-nostdlib++`. Explicit library dependencies and link options still work.

Both default to `false` and declare `scope = "target"`: execution tools retain
their default libraries unless explicitly configured by a transition. Set both
when supplying a replacement C++ library, such as a privately built libc++.
Keep replacement headers, libraries, and ABI configuration consistent.

These settings do not suppress C/SDK or compiler builtin headers, the C runtime,
startup objects, compiler-rt, or the separately selected unwinder. They do not
change optimization policy or MSVC CRT selection (`/MT` versus `/MD`).
On MSVC targets the library opt-out removes the toolchain's libc++ default
library; it does not use the broader `/NODEFAULTLIB` or `/Zl` options.

### Header checks and modules

The toolchain supports the following opt-in features. Set `features` on a target or package to enable them selectively, or use the command-line flags below. Pass each feature as a separate `--features` flag.

| Option | Purpose |
| --- | --- |
| `features = ["emit_relocs"]` | Retain relocations on Linux executable and shared library links for post-link tools such as [BOLT](#post-link-optimization-with-bolt). |
| `--features=parse_headers` | Check headers as standalone translation units to catch missing includes. |
| `--features=layering_check` | Require direct dependencies for included headers and check access to private headers. |
| `--process_headers_in_dependencies` | Run enabled header checks in dependencies too. This is off by default and does not enable `parse_headers` itself. |
| `--features=use_header_modules` | Reuse compiled libc++ and dependency headers to reduce repeated parsing. Requires Bazel 9.3 or later. |
| `features = ["header_modules"]` | Compile a library's headers into a module for consumers. Requires `use_header_modules` and headers that compile on their own. |

For example, check headers and dependency declarations throughout a build with the following flags.

```sh
bazel build --features=parse_headers --features=layering_check --process_headers_in_dependencies //:app
```

Header parsing, module maps, and layering checks work with the Clang driver, including MinGW Windows targets. They are not implemented for MSVC/clang-cl targets.

Compiled header modules can speed up incremental builds after the initial module build, but require compatible dependencies and currently do not work for Windows targets. See the [header module guide](toolchain/features/header_modules/README.md) for setup and limitations.

### Registering a subset of all toolchains

Use the toolchain module extension:

```starlark
toolchain = use_extension("@llvm//extensions:toolchain.bzl", "toolchain")

toolchain.exec(arch = "x86_64", os = "linux")
toolchain.exec(arch = "aarch64", os = "linux")
toolchain.target(arch = "x86_64", os = "linux")
toolchain.target(arch = "aarch64", os = "linux")
toolchain.target(arch = "riscv64", os = "linux")

use_repo(toolchain, "llvm_toolchains")

register_toolchains("@llvm_toolchains//:all")
```

This registers the prebuilt toolchains for the cross-product of the specified
exec and target platforms. For source-built stages, also register
`@llvm_toolchains//bootstrap:all` to use the same platform subset.

If you need finer control, register individual toolchain targets. You can list them with:

```sh
bazel query 'kind("^toolchain rule$", @llvm//toolchain:all)'
```

### Linux UAPI header defaults

Linux headers default to a version compatible with the target libc. A root
module that needs newer UAPI declarations can choose a default independently
of its libc version:

```starlark
kernel_headers = use_extension("@llvm//kernel/extension:kernel_headers.bzl", "kernel_headers")
kernel_headers.configure(default_version = "6.6")
use_repo(kernel_headers, "kernel_headers")
```

The version must be an indexed major.minor release. A target platform's
explicit `@llvm//constraints/kernel/linux:<version>` constraint takes
precedence. Without a `configure` tag, libc-derived defaults are unchanged.
Only the root module may configure this default, and only once.

### Cgo compatibility
To make the vanilla Go compiler work with a fully hermetic toolchain, we had to send some patches upstream. Only versions of Go >= 1.27 are supported out of the box.

To use this toolchain with earlier versions of Go, the compiler must be built from source with our patches. Luckily `rules_go` supports this.

```
bazel_dep(name = "rules_go", version = "0.61.0")

go_sdk = use_extension("@io_bazel_rules_go//go:extensions.bzl", "go_sdk")
go_sdk.from_file(
    name = "go_sdk",
    experimental_build_compiler_from_source = True,
    go_mod = "//:go.mod",
    patch_strip = 1,
    patches = [":go_compiler_flags.patch"],
)
use_repo(go_sdk, "go_sdk")
```

[Contents of the compiler path](https://raw.githubusercontent.com/hermeticbuild/hermetic-llvm/6420a65bdfe61eba18ceabe58f95162a6ea10a47/e2e/wasm/go_compiler_flags.patch)

e2e/wasm has an example of a fully working Cgo setup.

### Reproducible output paths

The first segment of the output directory (`bazel-out/<cpu>-<compilation_mode>/...`) is the value of `--cpu`, which defaults to the auto-detected host CPU and does not follow `--platforms`. The same `--platforms` therefore gives `darwin_arm64-<compilation_mode>` on a macOS arm64 host and `aarch64-<compilation_mode>` on a Linux arm64 host.

This leaks into artifacts. Bazel-generated `.go` sources are compiled from their output path, and the Go linker records source paths in the `pclntab`, so the directory name ends up inside the binary and the same target built on two hosts gives two different binaries. Cgo packages are affected too: they record `cgo_ldflag` directives in the compiled `.a`, and those flags contain these same output paths, so every cgo `.a` differs across hosts as well. The linker consumes those as arguments rather than embedding them, so they do not change the binary, but they do prevent cross-host cache hits.

Deriving the name from the platform label instead makes it host-independent, at the cost of a one-time full cache miss:

```sh
--experimental_platform_in_output_dir
```

Identical `constraint_values` still do not guarantee identical paths. The name comes from the platform's target name, so a differently named copy, or even an `alias()` to the same platform, gets its own directory and its own binary. Adding `--experimental_use_platforms_in_output_dir_legacy_heuristic=false` switches to a hash of the label, which stops same-named platforms in different packages from colliding but is still label-derived.

### Usage with Rust
We highly recommend using [rules_rs](https://github.com/hermeticbuild/rules_rs) to seamlessly interop the Rust and CC toolchains. It is best to use the toolchains and platforms defined by that ruleset to configure everything properly.

If you wish to setup things manually, you will likely require a few flags:
- Rust passes `-lgcc_s` when linking, so make sure you have not set `--@llvm//config:experimental_stub_libgcc_s=False`.
- Rust `cc-rs` crate does not properly account for `$AR` and `$ARFLAGS` env vars, so it does not work when `llvm-libtool-darwin` is used as the archiver. You will want to set `--@rules_cc//cc/toolchains/args/archiver_flags:use_libtool_on_macos=False` to avoid failure in build scripts using `cc-rs`.
- Rust forces `-no-pie` when linking musl targets, while we default to `-static-pie`, which are incompatible. You can configure your platform with the `@llvm//constraints/pie:off` constraint_value to harmonize the link flags.

## Supported platforms

✅ Currently supports cross-compilation between all combinations of the following platforms:

| To ↓ / From → | macOS aarch64 | macOS x86_64 | Linux aarch64 | Linux x86_64 | Windows x86_64 | Windows aarch64 |
|---------------|---------------|--------------|---------------|--------------|----------------|-----------------|
| **aarch64-apple-darwin** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **x86_64-apple-darwin**  | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **aarch64-linux-gnu ¹**  | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **x86_64-linux-gnu ¹**   | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **riscv64-linux-gnu ¹**   | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **s390x-linux-gnu ¹**     | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **armv7-linux-gnueabihf ¹** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **aarch64-linux-musl**   | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **x86_64-linux-musl**    | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **riscv64-linux-musl**    | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **s390x-linux-musl**      | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **armv7-linux-musleabihf** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **aarch64-windows-gnu ²**| ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **x86_64-windows-gnu ²** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **aarch64-windows-msvc ³** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **x86_64-windows-msvc ³** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **bpfeb** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **bpfel** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **wasm32-unknown-unknown** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **wasm64-unknown-unknown** | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

¹ See "GNU C Library" section for glibc version selection.

² See "Windows" section.

³ Native Windows Stage 0 execution uses the published GNU/MinGW-built LLVM
prebuilt; clang-cl still emits the MSVC target ABI. Source-built bootstrap
stages also support native Windows execution. See "Windows" section.

### WASI

Wasm32 C programs are supported with statically linked wasi-libc.

To target WASI Preview 1:
`--platforms=@llvm//platforms:wasi_wasm32`

Explicit variants are `wasi_wasm32_p1`, `wasi_wasm32_p1_threads`,
`wasi_wasm32_p2`, and `wasi_wasm32_p3`. P2/P3 require LLVM 22+ and produce
WebAssembly components. WASI C++ standard-library integration is not yet
implemented in hermetic-llvm.

On WASI, `--@llvm//config:ubsan=True` traps on undefined behavior without a diagnostic runtime.

### musl

Only static linking against the latest version of musl is supported for now.

To target musl:
`--platforms @llvm//platforms:linux_aarch64_musl`

> By default, binaries are fully statically linked (no dynamic linker at all).

### GNU C Library (glibc) versions

Compiling and linking dynamically against specific glibc versions is supported.
The earliest supported version is 2.17 for x86_64, AArch64, ARMv7, and s390x,
and 2.27 for RISC-V. The default is 2.28, except for RISC-V, which defaults to 2.33.

To select an older supported version explicitly, use:
`--platforms=@llvm//platforms:linux_x86_64_gnu.2.17`

Behind the scenes, code is compiled with headers for the selected glibc and linked against compatible stubs.

This ensures your program runs on systems with that glibc version or newer without using newer symbols.

### C++ standard library selection

Both libc++ and libstdc++ are supported. libc++ is selected by default.

To select libstdc++ for a Linux glibc target, add a
`@llvm//constraints/cxxstdlib:libstdcxx.<version>` constraint to the target
platform. Supported versions are the entries declared by
`GCC_VERSIONS` in `@llvm//3rd_party/gcc:version.bzl`; the default selected
libstdc++ source is the latest declared version.

```starlark
platform(
    name = "linux_x86_64_gnu_2_28_libstdcxx_17_0_0",
    constraint_values = [
        "@platforms//os:linux",
        "@platforms//cpu:x86_64",
        "@llvm//constraints/libc:gnu.2.28",
        "@llvm//constraints/cxxstdlib:libstdcxx.17.0.0",
    ],
)
```

Then build with that platform:

```sh
bazel build --platforms=//:linux_x86_64_gnu_2_28_libstdcxx_17_0_0 //:app
```

libstdc++ supports both static and dynamic C++ runtime linkage. With Bazel's
default dynamic mode, `cc_binary` defaults `linkstatic` to `True`, which selects
static libstdc++. To use the shared C++ runtime, set `linkstatic = False`:

```starlark
cc_binary(
    name = "app",
    srcs = ["main.cc"],
    linkstatic = False,
)
```

`--dynamic_mode=off` forces the static runtime path, even when
`linkstatic = False`. Static C++ runtime linkage does not require static libc
linkage. The static archive includes the C++ ABI support from libsupc++ and uses
rules_cc's PIC configuration. The default toolchain configuration produces
position-independent code suitable for shared libraries.

At the moment, libstdc++ support is limited to Linux glibc targets. Additional
targets can be added based on demand; musl + libstdc++ is feasible too, even if
it is an uncommon configuration.

### ARM (armv7)

armv7 targets default to NEON. Cores without NEON can be selected by adding
an FPU constraint to the target platform:

- `@llvm//constraints/fpu:vfpv3-d16`: e.g. Cortex-A9 without NEON, and the
  Debian `armhf` baseline.
- `@llvm//constraints/fpu:vfpv4-d16`: e.g. Cortex-A7 without NEON.

> The FPU constraint lives here for now and will be migrated to
> [bazel-contrib/platforms_contrib](https://github.com/bazel-contrib/platforms_contrib)
> once its shape is defined upstream. Tracking issue:
> [bazel-contrib/platforms_contrib#4](https://github.com/bazel-contrib/platforms_contrib/issues/4).

### Windows

Windows targets support both the GNU and native MSVC ABIs. MinGW-w64 targets use
UCRT by default; MSVCRT can be selected by adding the
`@llvm//constraints/windows/crt:msvcrt` constraint to the target platform. This
CRT constraint selects a MinGW-w64 runtime flavor; it does not select the MSVC
target ABI.

Repository-provided Windows platforms use the
`@llvm//constraints/windows/abi:gnu` ABI. User-defined Windows platforms that
omit this toolchain-specific constraint retain the same MinGW behavior. The
`gnullvm` value is accepted for Rust compatibility and uses Clang's GNU Windows
target environment.

The native MSVC ABI is available through
`@llvm//platforms:windows_x86_64_msvc` and
`@llvm//platforms:windows_aarch64_msvc`. These target toolchains use clang-cl,
lld-link, the Microsoft Visual C++ runtime and Windows SDK, and a statically
linked libc++. Their compile and link actions support macOS, Linux and native
Windows execution platforms at every bootstrap stage. Stage 0 native Windows
execution selects the published GNU/MinGW-built LLVM prebuilt and uses its
clang-cl/lld-link tools. Later bootstrap stages build their GNU/MinGW-compatible
Windows LLVM tools from source. An MSVC-built LLVM execution prebuilt is not
required. Using the Microsoft inputs requires explicit acceptance of both
licenses:

```sh
bazel build \
  --platforms=@llvm//platforms:windows_x86_64_msvc \
  --repo_env=BAZEL_MSVC_RUNTIME_VISUAL_STUDIO_EULA=1 \
  --repo_env=BAZEL_WINDOWS_SDK_EULA=1 \
  //:app
```

MSVC targets default to the dynamic CRT (`/MD`). Select the static CRT (`/MT`)
with `--features=-dynamic_link_msvcrt --features=static_link_msvcrt`.
With `--compilation_mode=dbg`, the debug variant of the selected CRT is used
instead (`/MDd` or `/MTd`), for user code and the C++ runtime libraries alike.
Binaries built with `/MDd` need the debug runtime DLLs at runtime (such as
`ucrtbased.dll` and `vcruntime140d.dll`, plus `msvcp140d.dll` with Microsoft
STL), which come with Visual Studio and the Windows SDK and may not be
redistributed.
Sanitizers, coverage/FDO, header parsing, module maps, and layering checks are
not yet supported for MSVC targets; requests for unsupported features fail
during analysis rather than being ignored.

To use Microsoft STL, derive a Windows MSVC platform and set the C++
standard-library constraint to `msvcstl`.

```starlark
platform(
    name = "windows_x86_64_msvcstl",
    parents = ["@llvm//platforms:windows_x86_64_msvc"],
    constraint_values = ["@llvm//constraints/cxxstdlib:msvcstl"],
)
```

Build with `--platforms=//:windows_x86_64_msvcstl` and the same SDK
acceptance flags as above. For ARM64, use
`@llvm//platforms:windows_aarch64_msvc` as the parent.

Microsoft STL uses native MSVC wide-stdio behavior. Its headers select the
STL library through COFF directives using the configured CRT mode.
Applications built with `/MD` need the matching Visual C++ redistributable at
runtime.

### macOS notes

Cross-compiling to macOS from any host is supported.

By default, the official macOS SDK is downloaded from Apple CDN and used hermetically.
We use a cross-platform reimplementation of `pkgutil` to unpack SDK packages, which works on all hosts.

To use the non-hermetic macOS SDK installed locally use:

```starlark
osx = use_extension("@llvm//extensions:osx.bzl", "osx")
osx.from_host()
```

### RISC-V

For now, RISC-V support is limited to Linux and currently hard-wired to the
rv64gc ISA and lp64d ABI while we work out a clean way to configure freestanding
targets and ISA matrices.

### Other platforms

In theory, this toolchain can target all LLVM-supported targets.
We prioritize adding support based on demand.

# Selecting the LLVM version

This module allows choosing a specific LLVM version for both the compiler and the runtimes.

### Configure via `use_extension(...)`

To select another LLVM release (for example `22.1.0`), configure the `llvm` extension before `use_repo(...)`:

```starlark
llvm = use_extension("@llvm//extensions:llvm.bzl", "llvm")
llvm.version(llvm_version = "22.1.0")
```

If prebuilts are unavailable for the selected LLVM version, register
`@llvm//toolchain/bootstrap:all` or, if you use the
[toolchain module extension](#registering-a-subset-of-all-toolchains),
`@llvm_toolchains//bootstrap:all`. Then pass:

`--@llvm//toolchain:bootstrap_stage=stage1_from_source`

This builds the compiler from source with the stage 0 prebuilt seed.

When building LLVM libraries or tools from source, the module includes the
AArch64 and X86 backends. To target another architecture, request its backend:

```starlark
llvm.configure(targets = ["RISCV"])
```

Requests from all modules are combined. Prebuilt compilers are unaffected.

### Starlark LLVM version variables

The `@llvm-project` repository exposes LLVM version variables:

```starlark
load("@llvm-project//:vars.bzl", "LLVM_VERSION", "llvm_vars")
```

# Additional LLVM targets

This module exposes LLVM and runtime projects as first-class Bazel packages, so you can depend on them directly.

### Consume via `use_extension(...)`

Add this to your `MODULE.bazel`:

```starlark
bazel_dep(name = "llvm", version = "0.3.1")

llvm = use_extension("@llvm//extensions:llvm.bzl", "llvm")
use_repo(llvm, "llvm-project")
```

Then consume LLVM and runtime targets from `@llvm-project` in BUILD files:

```starlark
cc_binary(
    name = "llvm_driver",
    data = ["@llvm-project//llvm:llvm.stripped"],
)

cc_shared_library(
    name = "clang",
    deps = ["@llvm-project//clang:libclang"],
    visibility = ["//visibility:public"],
)

cc_library(
    name = "runtime_bundle",
    deps = [
        "@llvm-project//compiler-rt:clang_rt.builtins.static",
        "@llvm-project//compiler-rt:asan.static",
        "@llvm-project//libcxx:libcxx.static",
        "@llvm-project//libcxxabi:libcxxabi.static",
        "@llvm-project//libunwind:libunwind.static",
    ],
)
```

# Crossenv packages for use outside Bazel (WIP)

This is actively in progress. The goal is to produce working crossenv packages that mirror the Bazel toolchain contents so they can be reused by other build systems outside Bazel.

Current packaging targets include:

- `//prebuilt/llvm:for_linux_amd64_musl`
- `//prebuilt/llvm:for_linux_arm64_musl`
- `//prebuilt/llvm:for_macos_amd64`
- `//prebuilt/llvm:for_macos_arm64`
- `//prebuilt/llvm:for_windows_amd64`
- `//prebuilt/llvm:for_windows_arm64`
- `//prebuilt/llvm:for_windows_amd64_msvc`
- `//prebuilt/llvm:for_windows_arm64_msvc`

These targets are what release workflows use to produce `.tar.zst` artifacts today. The final crossenv UX and packaging layout are still being refined.
The MSVC archives use source-backed ThinLTO but intentionally do not use FDO:
the available Linux profile-training executables record Itanium C++ names,
which cannot profile the Microsoft-mangled C++ functions in the Windows LLVM
binaries.

Flang host compiler archives are built by `//prebuilt/flang:all` for the same
execution platforms. They contain the ThinLTO-built `flang` executable and its
licenses, not target intrinsic modules, Flang-RT, a linker, or a target sysroot.
Starting with LLVM 23, the `llvm-<LLVM version>-<revision>` release branches
build both LLVM and Flang from the same commit. The release is published only
after both sets of archives pass their build and checksum checks. Earlier LLVM
versions continue to publish LLVM prebuilts alone. Flang archives are not
standalone Fortran toolchains.

`@llvm//tools:flang` selects the matching minimal host prebuilt for the
execution platform in the default bootstrap stage. Source bootstrap stages
select a ThinLTO-built Flang executable and require
`--repo_env=HERMETIC_LLVM_INCLUDE_FLANG=1`.
The prebuilt path requires an indexed release for the selected LLVM version;
there is no fallback to another version or to a source build. For LLVM versions
without an indexed Flang release, only the source bootstrap path is available.

For LLVM 23 on Linux, macOS, and Windows targets,
`@llvm//runtimes/flang:intrinsic_modules`
builds the target's intrinsic `.mod` files as a directory, and
`@llvm//runtimes/flang:runtime` provides Flang-RT as `CcInfo`. Fetch their
source with `--repo_env=HERMETIC_LLVM_INCLUDE_FLANG=1`. A Fortran rule must
declare the module directory as a compile input and pass the runtime's linking
context to `cc_common.link`; the CC toolchain does not add Flang-RT implicitly.
WASI and freestanding targets do not provide these runtime inputs.

## Roadmap

See https://github.com/hermeticbuild/hermetic-llvm/milestone/1

## Users
- [OpenAI](https://github.com/openai/codex)
- [LLVM](https://github.com/llvm/llvm-project)
- [Aspect](https://github.com/aspect-build/aspect-cli)
- [ZML](https://github.com/zml/zml)
- [rules_py](https://github.com/aspect-build/rules_py)
- [rules_scala_native](https://github.com/Programming-Rivers/rules_scala_native)
- [JetBrains](https://github.com/JetBrains/intellij-community)
- [Nativelink](https://github.com/TraceMachina/nativelink)
- [formatjs](https://github.com/formatjs/formatjs)
- [Etsy](https://etsy.com)
- [Patagia](https://patagia.se)
- [OpenROAD](https://github.com/The-OpenROAD-Project/OpenROAD)
- [kepler-formal](https://github.com/keplertech/kepler-formal)
- [Xybrid](https://github.com/xybrid-ai/xybrid)
- [Google XLS](https://github.com/google/xls)
- [Google HEIR](https://github.com/google/heir)
- [Google gVisor](https://github.com/google/gvisor)
- [Drake](https://github.com/RobotLocomotion/drake)
- [Internet Computer](https://github.com/dfinity/ic)
- [rules_dotnet](https://github.com/bazel-contrib/rules_dotnet)
- [SoundCloud](https://soundcloud.com)
- [Datadog](https://github.com/DataDog/datadog-agent)

## Prior art

https://andrewkelley.me/post/zig-cc-powerful-drop-in-replacement-gcc-clang.html We were heavily inspired by (and rely on) the work of [Andrew Kelley](https://github.com/andrewrk) on the [zig](https://github.com/ziglang/zig) programming language compiler.

https://github.com/llvm/llvm-project which provides Bazel build definitions for many LLVM targets and the multicall/busybox machinery that is key to our small download sizes.

https://github.com/bazel-contrib/toolchains_llvm which provides a cross-compilation toolchain based on user-provided `sysroot`.

https://github.com/uber/hermetic_cc_toolchain which provides a Bazel cross-compilation toolchain built around the `zig` binary and its `cc` subcommand.

https://github.com/dzbarsky/static-clang which provides stripped subsets of LLVM binaries for lighter dependencies, as well as a starting point for missing LLVM target BUILD file authoring (`compiler-rt`, etc.).

## Thanks

None of this would have been possible without the support of [zml.ai](https://zml.ai/) for whom this toolchain was initially created. They are building a **high performance inference suite**.

A particular thank you to [@steeve](https://github.com/steeve), the founder of [zml.ai](https://zml.ai) for planting the idea and providing guidance and support.

Special mention for [@dzbarsky](https://github.com/dzbarsky), [@fmeum](https://github.com/fmeum), [@keith](https://github.com/keith), [@armandomontanez](https://github.com/armandomontanez) and others for their contributions, as well as [@trybka](https://github.com/trybka/) and the rest of the [bazelbuild/rules_cc](https://github.com/bazelbuild/rules_cc) team at Google for being supportive and reactive.

## In memory of

This project is dedicated to the memory of Corentin's beloved cat "Koutchi" aka "Garçon" who was everything to him.
To his little star dust <3

![IMG_1840 2](https://github.com/user-attachments/assets/333760d2-d2e1-4e69-9a20-6c3ead575b5e)
