# Profile-guided optimization

A workload describes one run of a program. Bazel can use the same workload
to train the compiler before linking and BOLT after linking. Each stage
collects its own profile. If you already have a profile, you can skip
training for that stage.

The rules in `@llvm//rules/experimental` may change between releases.

| Task | Rule reference |
| --- | --- |
| [Train a binary](#train-a-binary-with-workloads) | [`llvm_workload`](../../docs/llvm_workload.md), [`llvm_fdo_binary`](../../docs/llvm_fdo_binary.md) |
| [Train a shared library](#train-a-shared-library) | [`llvm_fdo_shared_library`](../../docs/llvm_fdo_shared_library.md) |
| [Reuse counts](#reuse-an-existing-profile) or [train after inlining](#context-sensitive-fdo-bazel-9) | [`llvm_fdo_profile`](../../docs/llvm_fdo_profile.md) |
| [Optimize startup order](#temporal-profiling-and-link-order) | [`llvm_profdata_order`](../../docs/llvm_profdata_order.md), [`llvm_order_file`](../../docs/llvm_order_file.md) |
| [Rewrite a linked executable](#post-link-optimization-with-bolt) | [`llvm_bolt_profile`](../../docs/llvm_bolt_profile.md), [`llvm_bolt_binary`](../../docs/llvm_bolt_binary.md) |

You can also [collect compiler profiles manually](#collect-compiler-profiles-manually).
When distributing a Linux binary, check the [shared library layout](#packaging-optimized-linux-executables).

## Train a binary with workloads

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

### Train a shared library

For a `cc_shared_library`, load `llvm_fdo_shared_library` from
`@llvm//rules/experimental:llvm_fdo_shared_library.bzl`.
When training, its `driver` must list the original library in `dynamic_deps` and
exercise it during training. Downstream binaries can then put the optimized
label in their own `dynamic_deps`. The library keeps its original linking
identity. This requires dynamic linking support, which excludes musl here.
To train separately, set `program` to the driver and `library` to the
original shared library on `llvm_fdo_profile`. Pass the resulting profile
to `llvm_fdo_shared_library` without a driver.
See the [executable and shared library example](https://github.com/hermeticbuild/hermetic-llvm/blob/main/e2e/rules_cc/fdo/BUILD.bazel).

### Reuse an existing profile

`llvm_fdo_binary` and `llvm_fdo_shared_library` accept `profile` in place of
`workloads`. Supply an indexed LLVM `.profdata` file or a non-test target
that produces exactly one such file.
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

### Context-sensitive FDO (Bazel 9+)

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

## Collect compiler profiles manually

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

## Temporal profiling and link order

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
runtime. The workload wrappers above also accept this setting for ordinary
FDO training and expose the traces in the `fdo_profile` output group.

All instrumented code in the same image must agree on temporal profiling.
Mixing ordinary and temporal IR instrumentation can turn timestamps into
spurious counts. Rules that generate LLVM IR through this toolchain's Clang
compile actions inherit `-ftemporal-profile`. Other compilers must implement
the same mode when generating profiles. Their rules can read
`@llvm//config:fdo_instrumentation` through Skylib's `BuildSettingInfo`.

### Link with an order file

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

### Derive a link order from a profile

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

### Train once for compiler counts and startup order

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

## Post-link optimization with BOLT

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

### Train separately or combine with compiler FDO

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

## Packaging optimized Linux executables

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
