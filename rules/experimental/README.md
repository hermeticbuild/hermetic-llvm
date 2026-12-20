# Profile-guided optimization

You can train and optimize a program in a single `bazel build`. Bazel
builds the program, runs it on representative inputs and uses the
measurements from those runs, called a **profile**, to optimize it.

The key is to describe **how to run the program** separately from
**which program to run**. An [`llvm_workload`](../../docs/llvm_workload.md)
target holds arguments, input files and environment variables. It has no
executable of its own. The rule that consumes the workload chooses the
executable and when to run it. You can reuse the same workload labels
across different builds of the program, from the first round of compiler
training to the final executable after linking.

The rules in `@llvm//rules/experimental` may change between releases.

### Set up a source checkout

The published 0.8.27 module predates these rules. For a reproducible
starting point with Bazel 9.3.2, put the following in `MODULE.bazel`.
Use a newer revision to pick up subsequent fixes.

```starlark
bazel_dep(name = "llvm", version = "0.0.0")
bazel_dep(name = "rules_cc", version = "0.2.29")

git_override(
    module_name = "llvm",
    remote = "https://github.com/hermeticbuild/hermetic-llvm.git",
    commit = "1a98fe3b25f492555ed8e90478d092d1a317b8cf",
)

register_toolchains("@llvm//toolchain:all")
```

## Choose a technique

Start with feedback-directed optimization (FDO), also called profile-guided
optimization (PGO) in LLVM. Choose a workload that exercises the behavior
you care about and measure the result on separate inputs.

| Technique | When to try it | Runs per workload | LLVM guide |
| --- | --- | --- | --- |
| [Compiler FDO](#train-a-binary-with-workloads) | Give the compiler execution counts so it can favor the branches and functions your program uses most. | 1 | [Instrumentation](https://clang.llvm.org/docs/UsersManual.html#profiling-with-instrumentation) |
| [Context-sensitive FDO (CSFDO)](#context-sensitive-fdo-bazel-9) | Different callers take different paths through the same function. Measure each copy the compiler places in a caller. | 2 total | [Two-stage profiling](https://clang.llvm.org/docs/UsersManual.html#cmdoption-fcs-profile-generate) |
| [Temporal profiling and link order](#temporal-profiling-and-link-order) | Cold startup matters. Group functions first called during startup to reduce page faults. | 1, shared with compiler FDO | [Function ordering](https://llvm.org/docs/CommandGuide/llvm-profdata.html#order) |
| [BOLT](#post-link-optimization-with-bolt) | A large executable spends time fetching instructions. Rearrange frequently executed machine code after linking. | 1, in addition to any compiler training | [BOLT](https://github.com/llvm/llvm-project/tree/main/bolt) |

These counts assume a fresh build with training enabled. Bazel can reuse
cached results. You can also [supply a profile](#reuse-an-existing-profile)
or [link with an existing order file](#link-with-an-order-file) to skip
the corresponding training. If you need to train outside Bazel, see
[manual collection](#collect-compiler-profiles-manually).

> **Using shared libraries on Linux?** The FDO and BOLT wrappers forward
> the program's runtime files, but `bazel run` can still fail to find a
> library. Check the [library search paths](#packaging-optimized-linux-executables)
> before training or packaging.

## Train a binary with workloads

Suppose `:word_count` reads a file and accepts an optional `--utf8` flag.
We want to optimize it for both large files and Unicode text. Keep the
original target and add two workloads and an
[`llvm_fdo_binary`](../../docs/llvm_fdo_binary.md) target in the same
`BUILD.bazel` file.

The examples use `cc_binary`. You can wrap an executable from another
ruleset or combine languages if the participating rulesets support the
[profiling mode you choose](#cross-language-builds).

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

Build the optimized target.

```sh
bazel build //:word_count_optimized
```

On a fresh build, Bazel does the following.

1. **Instrument.** Build and link `:word_count` in `opt` mode with counters
   that record how often the program takes each code path.
2. **Train.** Run that executable once with `:large` and once with `:unicode`.
   Each run is a separate Bazel action with its own inputs and raw profile
   output. Bazel can run them in parallel.
3. **Merge.** Use `llvm-profdata` to combine the counts into one indexed
   profile, a `.profdata` file the compiler can read. A longer run can
   contribute more counts than a shorter one.
4. **Optimize.** Rebuild `:word_count` in `opt` mode using the profile.
   The result is the executable `:word_count_optimized`.

Change only `unicode.txt` and Bazel can reuse the training result for
`:large`. Build `//:word_count` directly and neither workload runs.
To get the profile alongside the executable, request its output group.

```sh
bazel build //:word_count_optimized --output_groups=+fdo_profile
```

### Writing a workload

* Put input files in `data`. In `args`, pass one argument per item.
  A whole `$(execpath label)` argument expands to the path of one declared
  file. Bazel runs the program directly, without a shell.
* Use `env` for variables the program needs during training. Leave
  `LLVM_PROFILE_FILE` to the rule. The program must exit successfully and
  write out its counters. Keep `%` out of the wrapper name and package
  path because LLVM interprets it in profile filenames.
* Choose inputs that represent real use. For example, if the program runs
  as a service, give it a bounded request sequence and a way to exit.

### Cross-language builds

A workload runs an executable, regardless of which languages produced it.
For example, one run can exercise a request handler in one language and a
parser in another. Both can contribute to the same LLVM profile.

Each participating ruleset must translate Bazel's `--fdo_instrument` and
`--fdo_profile` settings into compatible LLVM instrumentation and profile
use for its compiler. The link must include the LLVM profiling runtime
during training. Linking through `rules_cc` alone does not instrument
code compiled by other rulesets. The FDO wrappers set these flags for you.
Check support for [CSFDO](#context-sensitive-fdo-bazel-9) and
[temporal profiling](#temporal-profiling-and-link-order) separately.
[BOLT](#post-link-optimization-with-bolt) operates on the linked executable
and has its own platform and link requirements.

### Build and run requirements

* Training requires a local or remote worker that can run the target program,
  including when cross-compiling. Basic FDO is tested with Bazel 8.9 and 9.3.
  MSVC targets are unsupported. To train locally on a compatible host while
  compiling remotely, use `--strategy=FdoTrain=sandboxed`. The wrapper's
  `exec_properties`, `exec_compatible_with` and execution tags apply to both
  training and profile merging.
* The FDO wrappers resolve `select()` on `target` in `opt` mode for both
  builds. They set Bazel's profile flags. Leave profile
  generation, profile use and coverage flags unset on the command line.
  The wrapper may be `testonly`, but the program and workload inputs must
  be usable by the non-test toolchain.
* The executable takes the wrapper's name, which can change `argv[0]`.
  Workload arguments apply only to training. Supply run arguments
  explicitly. For shared library lookup, see
  [Packaging optimized Linux executables](#packaging-optimized-linux-executables).
* Use separate workloads for independent processes. A fork without an
  exec can inherit a cached filename and lose temporal traces. Fresh
  processes get separate files. ELF images need build IDs to distinguish
  libraries with matching counter layouts.

### Train a shared library

Start with one profile for the whole application. In `rules_cc`,
`dynamic_deps` lists the shared libraries a program links against
dynamically. Libraries built from source through these dependencies can
inherit the application's instrumentation and use its profile on the
final build. Each library still links separately. Prebuilt libraries and
libraries loaded only at runtime do not get rebuilt.

To optimize a library independently, give
[`llvm_fdo_shared_library`](../../docs/llvm_fdo_shared_library.md) the
original `cc_shared_library` as `target` and an executable as `driver`.
The driver must list that library directly in `dynamic_deps`. The
workloads run the driver, so choose inputs that exercise the library.
On Linux, independent training requires an ELF build ID and indexes only
the requested library. On other platforms matching driver and library
functions can contribute to the same counters.

An ordinary binary can put the optimized library in its `dynamic_deps`.
Build that binary with `-c opt`. Mixing compilation modes can change
header-defined layouts across the library boundary, for example when a
field is conditional on `NDEBUG`.
Do not nest this wrapper under `llvm_fdo_binary` to give the library a
separate profile. The inner wrapper rejects the application's inherited
FDO settings. Shared library training requires dynamic linking, which
excludes musl in this toolchain.

To train separately, set `program` to the driver and `library` to the
original shared library on [`llvm_fdo_profile`](../../docs/llvm_fdo_profile.md).
Pass the resulting profile to `llvm_fdo_shared_library` without a driver.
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

The wrapper skips its own training. If `profile` refers to a generated
file, Bazel still builds its producer. A checked-in profile lets you
cross-compile without a worker that can run the target. Use a
profile representative of the target build. LLVM may discard counts for
functions whose control flow has changed. The `fdo_profile` output group
exposes the supplied file. A `filegroup` with `output_group = "fdo_profile"`
can also pass a training wrapper's profile to another target.

Use the same profile labels on connected products that share a library.
Configuration transitions in dependencies can retrain a profile with
different inputs. If this happens, supply a fixed indexed file. For local
functions in generated sources, keep compilation paths identical across
rounds. With Bazel 9, use `--experimental_output_paths=strip` and
`--config=cpp_path_mapping` from this repository's Bazel configuration
for both training and use. Check the actual paths if an action opts out.

## Context-sensitive FDO (Bazel 9+)

Suppose two callers use the same parser. One almost always sees plain
text and the other mostly sees Unicode. A single set of counts for the
parser hides that difference.

Set `context_sensitive = True` on either FDO wrapper. Bazel runs the same
workloads twice in one build. The first profile guides **inlining**, where
the compiler copies a function's body into its callers. The second round
measures those copies separately. The final build uses both profiles.
In this example, two workloads give four training runs. For a shared
library, the same driver runs in both rounds.

This takes an extra instrumented build and training round. It is most
useful when the compiler actually inlines code whose behavior varies by
caller. Automatic two-round training requires the default
`--@llvm//config:fdo_instrumentation=ir`, which adds counters to LLVM's
intermediate representation (IR). To combine CSFDO with temporal
profiling, [declare the two rounds separately](#train-once-for-compiler-counts-and-startup-order).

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

Bazel 9+ is required even if you supply both profiles. Each output group
contains one indexed file. To reuse the pair, pass
`fdo_profile` as `profile` and `cs_fdo_profile` as `cs_profile`. Omit
`workloads`, `driver` and `context_sensitive`. Bazel merges the two inputs
for optimization. Supplying a single combined file through `profile` alone
keeps the context-sensitive counts from reaching the compiler when using
ThinLTO (link-time optimization across modules).

Both wrappers can reuse a profile pair under any instrumentation mode.
Direct `llvm_fdo_profile` dependencies let the wrapper check which base
produced the CS counts. For imported files and filegroups, keep the pair
together yourself. To select ordinary or CS training, use an alias with
`actual = select(...)` pointing to two complete profile targets. Supplying
`base_profile` selects CS training before Bazel resolves a `select()`.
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

## Temporal profiling and link order

A function called once during startup may matter more to cold start time
than a function called thousands of times later. Temporal profiling adds
a trace of first calls to the compiler's execution counts. The linker can
then place startup code on fewer pages.

### Train once for compiler counts and startup order

Use [`llvm_fdo_profile`](../../docs/llvm_fdo_profile.md) when you need
the profile as a separate build target. Here `:training` runs the startup
workload once. The result feeds two consumers.

* The compiler uses the counts to optimize the code.
* [`llvm_profdata_order`](../../docs/llvm_profdata_order.md) uses the trace
  to produce a list of function names. [`llvm_order_file`](../../docs/llvm_order_file.md)
  passes that list to the linker for `:ordered_app`.

Use two binary targets with the same sources. If `:app` itself depended on
the order file, Bazel would need to run `:app` before it could link it.
Here `llvm_workload(name = "startup")` runs the program without arguments
until it exits. The name sets no time limit. To focus on startup, choose
a run that exits soon after initialization.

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

### Limits of startup ordering

* Generating an order requires temporal traces. Ordinary execution counts
  cannot recover the order of first calls. Set `instrumentation = "ir_temporal"`
  on the profile target or use the corresponding
  [build setting](#collect-compiler-profiles-manually).
* Link ordering supports Linux and macOS. Each executable or shared library
  you want to order needs its own dependency on `llvm_order_file`. A merged
  profile loses the association between each trace and the library that
  produced it. You cannot reconstruct independent orders per library or
  a single timeline across libraries from that file.
* Reusing the same list across links can trigger warnings for missing
  symbols, which can fail builds that treat warnings as errors. Inlining
  and dead code elimination can also remove functions. Verify the order
  of the remaining symbols with `llvm-nm -n`.

All instrumented code in an executable or library must agree on temporal
profiling. Mixing ordinary and temporal IR instrumentation can turn
timestamps into spurious counts. This toolchain's Clang compile actions
inherit `-ftemporal-profile`. Other compilers must implement the same
mode. Their rules can read `@llvm//config:fdo_instrumentation` through
Skylib's `BuildSettingInfo`.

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
underscore for macOS targets.

## Post-link optimization with BOLT

[`llvm_bolt_binary`](../../docs/llvm_bolt_binary.md) uses BOLT to rearrange
functions and frequently executed paths within functions after linking.
It can run on its own or after compiler FDO. It needs a separate profile
because it measures branches in the actual machine code of one executable.

### Check the limits before using BOLT

* **Target.** Both BOLT rules support dynamically linked GNU/Linux
  executables on x86-64 and AArch64, including when you import a profile.
  Static executables, musl, other CPUs and other operating systems are
  outside this support range.
* **Link.** Keep the symbol table and enable `emit_relocs` on the target
  that links the executable. This retains the relocation information
  BOLT needs to move code. Strip and package only after the rewrite.
* **Shared libraries.** BOLT rewrites the executable only. Dependencies
  in `dynamic_deps` can benefit from compiler FDO, but these rules do
  not rewrite the `.so` files. Check [runfiles and library lookup](#packaging-optimized-linux-executables)
  even when training succeeds.
* **Training.** Workload collection needs Bazel 9+ and a worker that can
  execute the target with `/proc/self/exe` available. It uses software
  instrumentation, so no hardware counters are needed. The tools build
  from LLVM source on demand and can run on a different OS or CPU.
* **Startup order.** BOLT reorders functions after the linker applies an
  order file. It can change the startup layout. Measure cold startup and
  steady-state performance separately if you combine them.

### Optimize a linked executable

This standalone example measures a no-argument run. For steady-state
throughput, use a workload that also exercises the program's main work.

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

Run `bazel build -c opt //:release`. BOLT uses the build configuration
you requested. Bazel instruments a separate copy of the linked program
for each workload and runs it. Each run must exit successfully and write
a nonempty profile. Bazel merges multiple runs, then BOLT uses the
resulting `.fdata` file to rewrite the original, uninstrumented executable.
Request `--output_groups=+bolt_profile` to export the profile as well.

### Train separately or combine with compiler FDO

[`llvm_bolt_profile`](../../docs/llvm_bolt_profile.md) lets you build
the profile separately. Here the same `:startup` workload trains two
different versions of the program in one `bazel build -c opt //:release_fdo`.

1. `:app_fdo` runs an instrumented build of `:app` for compiler counts,
   then rebuilds the executable with those counts.
2. `:layout` runs a BOLT-instrumented copy of `:app_fdo` to measure its
   final machine code. `:release_fdo` uses that profile to rewrite `:app_fdo`.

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

Set `context_sensitive = True` on `:app_fdo` to get three training runs
per workload on a fresh build. The first two train the compiler and the
last trains BOLT.

### Reuse a BOLT profile

Use the same executable for `program` on `llvm_bolt_profile` and `target`
on `llvm_bolt_binary`. A direct dependency lets Bazel reject a profile
from a different executable. For example, a profile for `:app` is unsafe
to reuse for `:app_fdo`. Changing compiler profiles, ThinLTO settings or
link order can change the machine code layout. Finalize library search
paths before collecting a BOLT profile. If you relink, regenerate any
exported `.fdata` file.

A matching `.fdata` file skips BOLT training and its worker requirement.
Training for any upstream FDO target still applies.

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

**A successful build can still produce an executable that fails under
`bazel run` or after unpacking.** This affects both `llvm_fdo_binary` and
`llvm_bolt_binary` when the program depends on shared libraries.

In Bazel, *runfiles* are the data files and libraries a program needs
at runtime. Both wrappers forward the original program's runfiles and run
environment. The Linux dynamic loader finds shared libraries using the
search paths recorded at link time. It does not consult Bazel's runfiles
manifest.

For example, suppose `:app` links against `libshared.so` and you build
an optimized target named `:release`.

* The linker may have recorded a path under `$ORIGIN/app.runfiles/`.
  `$ORIGIN` is the directory containing the executable.
* Bazel can put the library under `release.runfiles/`. Neither wrapper
  rewrites the embedded search path to match. If no other search path
  finds the library, the loader fails before the program starts.
* During **BOLT training only**, the `BoltTrain` action points
  `RUNFILES_DIR` at the original program's runfiles and adds its shared
  library directories to `LD_LIBRARY_PATH`. The shipped executable gets
  no such adjustment.

If `bazel run` fails, inspect the wrapper executable with
`llvm-readelf -d`. Compare the required library names (`NEEDED`) and
search paths (`RUNPATH` or `RPATH`) with its actual runfiles tree.
These wrappers do not guarantee that `bazel run` works for every
shared library layout.

### Package a self-contained layout

Choose a layout before linking. For example, install the executable as
`bin/app` and its matching library as `lib/libshared.so`. Set this on the
original `cc_binary` so the final executable searches that directory.
This path assumes the installed layout. It does not repair Bazel's
runfiles tree.

```starlark
linkopts = ["-Wl,-rpath,$$ORIGIN/../lib"],
```

Package the matching libraries from the optimized target's runfiles,
including any libraries they depend on. Each shared library must also
be able to locate its own dependencies. Include the program's data files
in the layout it expects. Copying the wrapper executable alone can omit
these inputs.

Test the package outside the Bazel output tree with `LD_LIBRARY_PATH`
unset so a local build cannot mask missing libraries.

## Collect compiler profiles manually

Use this path when you need to run the program outside Bazel, for example
on a device unavailable to your build workers. Use a plain binary target
and supply the resulting profile to [an FDO wrapper](#reuse-an-existing-profile).

The toolchain defaults to IR instrumentation. Use `frontend` if you need
counters tied to source constructs. To build an instrumented binary, run

```sh
bazel build --fdo_instrument=profiles --@llvm//config:fdo_instrumentation=frontend //:app
```

Running the binary writes raw profiles under `profiles/` relative to its working
directory. `LLVM_PROFILE_FILE` overrides the output location. All modes use
`--fdo_profile` for the optimized build.

`--@llvm//config:fdo_instrumentation` accepts `ir` (default), `frontend` and
`ir_temporal`. It affects ordinary profile generation. An explicit
`instrumentation` on `llvm_fdo_profile` overrides it for that target.
Coverage and post-inlining instrumentation are independent.

### Collect temporal traces manually

Run each startup workload separately and merge the raw profiles with
the matching LLVM release. On a compatible host, run

```sh
profiles="$(mktemp -d)"
LLVM_PROFILE_FILE="$profiles/%m-%p.profraw" bazel run -c opt \
    --fdo_instrument=profiles --@llvm//config:fdo_instrumentation=ir_temporal //:app
llvm-profdata merge "$profiles" -o startup.profdata
llvm-profdata show --temporal-profile-traces startup.profdata
```

Keep each run's raw files separate. LLVM cannot merge temporal profiles at
runtime. The FDO wrappers can do this automatically with the same
build setting and expose the traces in the `fdo_profile` output group.
