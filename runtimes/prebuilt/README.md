# Precompiled runtimes

Design decisions, implementation status, and remaining release gates are tracked
in the [implementation plan](../../plans/precompiled-runtime-catalogs.md).

Runtime catalogs are optional acceleration of the existing source builds,
not a promise that every platform, sanitizer or C++ library combination is
available precompiled. A matching archive supplies the same runtime facade as
a source build. Selection uses the platform and configuration of each consuming
binary, not one platform chosen for the entire build. For example, a build with
an x86_64 execution platform and an aarch64 target may need both x86_64 runtimes
for tools it builds and runs, and aarch64 runtimes for the resulting program.
Each selection must match its own C++ library, sanitizer and runtime profile
requirements, even when execution and target CPUs are the same. The execution
platform need not be the machine running Bazel.

The official catalog is intentionally conservative. Projects can maintain
their own catalogs for tuned runtimes, additional platforms, libc++ or
libstdc++ versions, and verified instrumentation combinations. The checked-in
official index starts empty: it must only list assets that have actually been
published. Producers cover Darwin compiler-rt, Linux glibc/musl compiler-rt and
C++ libraries, and musl libc. Publication must pass the corresponding executable
integration tests; merely listing a library in an archive does not establish
sanitizer support.

| Producer | Platforms | Library/instrumentation variants |
| --- | --- | --- |
| `compiler_rt_darwin` | macOS arm64, x86_64 | ASan, UBSan and their combination |
| `compiler_rt_linux` | Linux glibc/musl aarch64, x86_64 | ASan, MSan and UBSan on glibc; MSan on musl |
| `cxxstdlib_linux` | Linux glibc/musl aarch64, x86_64 | libc++/libc++abi or a selected GCC libstdc++, with LLVM libunwind; ordinary/ASan/MSan on glibc, ordinary/MSan on musl |
| `musl_linux` | Linux musl aarch64, x86_64 | Libc, headers and startup objects for ordinary/MSan consumers |

These are producer layouts, not blanket execution-support claims. Darwin Intel
execution is deferred in this prototype; cross-built inspection is not native
sanitizer verification. See the plan for the exact verified configurations.

Linux MSan requires an instrumented C++ library, not just `libclang_rt.msan.a`.
Both C++ library source wrappers preserve the selected ASan/MSan instrumentation.
The catalog distinguishes ordinary, ASan and MSan C++ variants through required
features, and constrains the selected library family, exact GCC version when
applicable, target CPU and libc ABI. Different library families/versions and
instrumented/uninstrumented variants cannot substitute for each other. This
does not provide MSan on macOS/Windows or make arbitrary uninstrumented project
dependencies MSan-safe. LLVM libunwind retains its separate source build policy;
an MSan C++ bundle does not claim every low-level runtime is instrumented.
The embedded sanitizer symbolizer's private exception personality is isolated
from application code, so its libc++abi does not hijack libstdc++ typed catches.
Linux compiler-rt archives include that internal symbolizer; prebuilt consumers
must not rebuild its LLVM dependencies or need an external symbolizer on `PATH`.
The Linux C++ bundles also include LLVM libunwind, under its existing low-level
sanitizer policy. A matching download supplies it without recompilation; an
MSan C++ bundle does not claim that libunwind itself is instrumented.

## Download and fallback policy

Both settings default to `true`:

| Allow downloads | Source fallback | Result |
| --- | --- | --- |
| `false` | either | Build from source; do not fetch runtime archives. |
| `true` | `true` | Use an exact prebuilt match, otherwise build from source. |
| `true` | `false` | Require a prebuilt match; fail analysis if one is missing. |

```text
--@llvm//config:runtime_allow_download=false
--@llvm//config:runtime_allow_source_fallback=false
```

These settings affect runtime archives, not compiler, source or SDK downloads.
Once an archive is selected, a download or checksum failure is an error. It is
not silently hidden by compiling something else.

## Project-owned catalogs

Add this to the root `MODULE.bazel`:

```starlark
runtime_prebuilts = use_extension(
    "@llvm//extensions:runtime_prebuilts.bzl",
    "runtime_prebuilts",
)
runtime_prebuilts.index(
    file = "//toolchains:runtime-catalog.json",
    inherit = False,
)
use_repo(runtime_prebuilts, "runtime_prebuilts")
```

Export the JSON file from its BUILD package. `inherit = False` makes project
catalogs exclusive. The default, `True`, also consults the official index.
Multiple `index` tags can compose catalogs; conflicting IDs or ambiguous
selectors are rejected rather than resolved by download order. Only the root
module may choose indexes for the build. `@llvm//...` and `@platforms//...`
labels have their usual stable meaning; `//...` setting labels refer to the
module containing the catalog.
Settings/constraints referenced by the generated repository must be visible to
it (normally `//visibility:public`). Runtime profiles selected through the
label flag need the same visibility when used outside their defining package.

## Controlled and tuned builds

Application `--copt`, `--cxxopt`, `--conlyopt` and `--linkopt` flags remain
cleared at the runtime boundary. Generic releases keep that controlled policy.
Use an explicit runtime profile to pass selected options to a custom runtime:

```starlark
load("@llvm//runtimes/prebuilt:profile.bzl", "runtime_profile")

runtime_profile(
    name = "x86_64_v3_runtimes",
    copts = ["-march=x86-64-v3", "-mtune=znver4", "-g"],
    cxxopts = [],
    conlyopts = [],
    linkopts = [],
)
```

Select it with `--@llvm//config:runtime_profile=//toolchains:x86_64_v3_runtimes`.
Custom profiles require Bazel's rule extension APIs (Bazel 8+). The generic
source profile remains available without them; prebuilt profile verification
requires those APIs. Supplying an arbitrary `cc_args_list` without profile
metadata is source-only, never treated as an empty generic profile.
Options may use `select()` and retain
their order, spelling and duplicates. There is no shell splitting or automatic
inheritance of arbitrary application flags. Component-required options still
apply. Use `--@llvm//config:runtimes_optimization_mode=debug` to select the
existing debug runtime policy.

Mode-dependent `select()` branches in a runtime profile see the runtime's own
configuration: `optimized` uses Bazel's `opt` mode and `debug` uses `dbg`,
regardless of the application's `-c` setting. Runtime libraries are not stripped
by the application's `--strip` policy. Source fallback, archive production and
prebuilt selection evaluate the profile in that same runtime configuration.
Fission compatibility records only the runtime's effective mode. For example,
`--fission=dbg` does not change an optimized runtime's profile; Bazel's normal
fission behavior for the application and active runtime modes is unchanged.

Application build mode and runtime policy are separate. For example,
`-c dbg --@llvm//config:runtimes_optimization_mode=optimized` debugs the
application while retaining optimized runtimes; `-c opt` together with
`runtimes_optimization_mode=debug` selects debuggable runtimes for an optimized
application. The debug runtime policy uses symbols and `-O0` for ordinary
runtimes, but compiler-rt sanitizers retain their required `-O1` policy.
It does not implicitly select a C++ library's ABI-changing debug mode.

Generic releases should prioritize library/ABI and sanitizer correctness, with
a small optimized/debug policy matrix. CPU tuning and arbitrary compiler/linker
flags are an opt-in custom-profile facility, not a promise to publish their
Cartesian product. Component-required flags may override profile options.
Generated runtime source paths use a stable `generated/...` prefix in debug
information and filename-derived diagnostics; application paths are unchanged.
Clang 23 does not apply that prefix mapping to ASan's module filename. Linux
archive producers using the minimal compiler must also use
`--experimental_output_paths=strip` to make
generated action-input paths independent of Bazel's configuration ID. The
producer CLI and Linux integration harness set it automatically. The harness
checks generated ASan libraries with and without UBSan for byte equality.
Ordinary source builds and downloaded consumers do not
require this producer option. Immutable staging still rejects differing bytes
under an existing asset name.

Publication records the selected options, runtime optimization mode, effective
runtime compilation mode, enabled/disabled Bazel features, macOS deployment
version, and relevant native controls including fission, PIC, coverage, stripping, per-file options
and FDO. Application personality features (`no_exceptions`, `no_rtti` and
`omit_frame_pointer`) are normalized because runtime rules always disable them
and apply their own component policy. Selection compares the resulting profile
exactly. In particular it does not
assume that `-O2`, `-O3`, `-g`, `-march` or `-mtune` variants are interchangeable.
The same requested profile is used by a source fallback. Additional project
settings can be required through an entry's `flag_values` map.

Producer Bazel version is recorded separately in `build_provenance`; it does
not require consumers to use that Bazel version. It does contribute to immutable
asset identity. Catalogs still reject overlapping compatible entries rather
than choosing arbitrarily between different producers' builds. Keeping debug
information at compilation/link time does not by itself establish delivery.
Darwin shared-library producers generate adjacent `.dSYM` bundles while their
declared link objects are available. The artifact's `debug_symbols` field records
the companion directory; imports retain the one-library `DefaultInfo` and expose
the symbols through runfiles, link inputs and the `runtime_debug_symbols` output
group. For a selected prebuilt, build its public runtime label with
`--output_groups=runtime_debug_symbols` to retrieve those files.

The optimized/debug Mach-O round trips pass UUID, import and runtime-owned line
checks for the helper and all four shared compiler-rt libraries (ASan, UBSan,
LSan and TSan). The producer is hidden, and removing the downloaded dSYM prevents
the lookup. These cross-build checks establish symbol delivery, not native Darwin
execution or sanitizer correctness. Split-DWARF delivery is not implemented:
active runtime `--fission` modes or custom runtime split-DWARF options use
source fallback, and strict-prebuilt requests fail. This includes Clang's
low-level `-split-dwarf-file`/`-split-dwarf-output` options forwarded through
`-Xclang` or `-Wp,`, not just the driver's `-gsplit-dwarf` spelling. Producers
reject such profiles instead of silently omitting their DWO/DWP payloads. This
restriction does not apply to ordinary `-g` runtime debug information or to application
fission when it is inactive in the runtime's own compilation mode.
Precompiled split-DWARF is intentionally outside this prototype's scope. A
supported upstream debug-import API and automatic end-to-end delivery are
separate follow-up work; the source fallback and explicit errors remain.
Linux x86_64's separate symbol probe passes all four combinations
of optimized/debug policy and static/shared runtime libraries: a downloaded
runtime-owned source line resolves with the producer workspace hidden, application
debug information disabled and external symbolizers unavailable. This verifies
runtime-owned lines, not just application frames.

Native FDO inputs and opaque native option values that cannot be fingerprinted
are source-only for now: they never match an archive, and publication rejects
them. Comparing a profile filename alone would not detect changed contents.

This is not automatic CPU feature detection. Select a tuned profile only for
targets that can execute its instruction set; `-mtune` alone usually changes
performance policy rather than the minimum ISA. Authors are responsible for
declaring any additional ABI-relevant constraints/settings of their packages.
Profiles are evaluated for each runtime's target, including execution tools;
use `select()` for architecture-dependent options in cross-compiling builds.

## Build and stage an archive

For the repository's initial Darwin compiler-rt bundle:

```sh
python3 prebuilt/runtimes/produce.py \
  --llvm-version 23.1.6 \
  --bundle @llvm//prebuilt/runtimes:compiler_rt_darwin \
  --bundle @llvm//prebuilt/runtimes:compiler_rt_darwin_execution \
  --output-dir /tmp/llvm-runtime-release
```

This uses the matching released minimal compiler and indexed LLVM sources,
builds from source, then stages checksummed `.tar.gz` files, `catalog.json`
and `SHA256.txt`. It does not upload anything. Repeat for another version or
use `--merge path/to/existing/catalog.json`; existing releases are preserved,
and immutable IDs cannot be overwritten with different entries. Asset names
include the target CPU, exact LLVM version and a digest covering compatibility
metadata and producer provenance. The manifest also records separate profile,
compatibility and provenance hashes.

The default optimized runtime archive is shared by ordinary application
`fastbuild`, `opt` and `dbg` builds; there is no need to stage it three times.
Stage a separate debug runtime with
`--bazel-option=--@llvm//config:runtimes_optimization_mode=debug`. Other explicit
runtime profiles, ABIs and instrumentation variants still need their own
matching archives. Native target/execution recipes reuse one archive when all
their metadata matches; cross-builds and differing host profiles remain
independently selected.

The second bundle covers the execution configuration used by helper
tools, for the CPU selected when producing that bundle; it does not also provide
runtimes for another execution CPU. Cross-build catalogs need entries for
every required execution and target platform and profile. Strict no-fallback
builds need compatible runtime entries for execution dependencies as well as
the requested target configuration; selection does not silently weaken the
policy for build tools.

For Linux, select target and execution platforms with the appropriate libc
constraints independently, and stage compiler-rt plus the selected C++ library:

```sh
python3 prebuilt/runtimes/produce.py \
  --llvm-version 23.1.6 \
  --bundle @llvm//prebuilt/runtimes:compiler_rt_linux \
  --bundle @llvm//prebuilt/runtimes:cxxstdlib_linux \
  --bundle @llvm//prebuilt/runtimes:compiler_rt_linux_execution \
  --bundle @llvm//prebuilt/runtimes:cxxstdlib_linux_execution \
  --bazel-option=--platforms=@llvm//platforms:linux_x86_64 \
  --bazel-option=--extra_execution_platforms=@llvm//platforms:linux_x86_64 \
  --bazel-option=--@llvm//config:msan=true \
  --output-dir /tmp/llvm-msan-runtimes
```

Use your own platform with `@llvm//constraints/cxxstdlib:libstdcxx.<version>`
to build libstdc++ instead of libc++. For a project-owned platform label, use
`--workspace` without `--llvm-version` so it resolves in that project. Replace
`x86_64` with `aarch64` for native arm64, or select different execution/target
platforms when cross-compiling. The `_execution` bundles use actual `cfg = "exec"`,
including `host_msan`/`host_asan` rather than the final program's sanitizer flags.
Strict consumers need matching entries for both configurations; declaring a
target MSan archive does not supply a build tool's ordinary C++ runtime.

The platform is also the source of truth for generation's libc implementation
and deployment baseline. For example, replace the target platform option with
`--bazel-option=--platforms=@llvm//platforms:linux_x86_64_gnu.2.17` to build for
glibc 2.17. The execution platform may still use glibc 2.28 if that suits the
machines running build tools. A project-owned platform can combine this libc
constraint with its selected C++ library and any additional ABI constraints.
Do not infer the target glibc from the producer machine or put a second,
potentially conflicting libc version in `runtime_profile`.

Custom generation uses the same `--workspace`, `--bundle`, and repeatable
`--bazel-option` interface for target/exec platforms, sanitizer settings and
explicit runtime profiles. Recipe targets declare their files and supported
feature combinations. Built-in Linux recipes distinguish glibc and musl;
musl has separate libc/loader payloads, linkage policy and capability claims.
Musl's source release remains pinned to 1.2.6; see [dynamic musl](#dynamic-musl)
for target/execution linkage and loader-deployment controls.
Unsupported combinations must not borrow another libc's archives. Matching a
glibc 2.17 constraint is not itself evidence that every sanitizer profile has
been executed on a 2.17 system.

For a custom `runtime_bundle` in your project, omit `--llvm-version`, pass
`--workspace`, and repeat `--bundle` for its components. Pass configuration
options using `--bazel-option=--@llvm//config:runtime_profile=//toolchains:my_profile`.
The producer always disables runtime downloads to avoid repackaging an existing
prebuilt and sets `--experimental_output_paths=strip` for stable paths in
path-mapping-capable runtime actions. These policies override conflicting
`--bazel-option` values. Custom LLVM source overrides currently disable official
prebuilt matching and publication; indexed release sources with custom runtime profiles
are supported.

`runtime_bundle` is defined in `@llvm//prebuilt/runtimes:defs.bzl`. Its `srcs`
and JSON `artifacts` descriptors are paired in order. Each descriptor supplies
`name` (the facade key, e.g. `libcxx/libcxx.static`), `kind`
(`static`, `shared`, `file` or `directory`) and archive-relative `path`.
Archive paths and facade keys use relative POSIX components: absolute paths,
`.`/`..`, backslashes and colons (including Windows drives/streams) are rejected.
Libraries provide `CcInfo`; directories preserve header `DirectoryInfo`.
Derived GNU link filenames and the libstdc++ shared-soname alias reuse the
selected base library; they do not need duplicate catalog entries.
Component, variant, target triple, OS/CPU/ABI constraints, and feature
capabilities are explicit. Include required headers as well as libraries for a
standalone package. A custom libstdc++ archive must constrain its selected GCC
version and libc ABI, not just claim `libstdc++` compatibility in general.
Packaging and dSYM tools use the configured execution-platform Python runtime,
not the target interpreter or a system-Python bootstrap.

Built-in bundles also include LLVM license texts, GCC's root `COPYING*` files
for GNU C++ libraries, and musl's `COPYRIGHT` for musl bundles. The manifest's
`notices` array inventories their archive-relative paths. Custom recipes can
add files or filegroups with `notice_files`; files are installed under
`licenses/` by basename. Rename conflicting basenames before packaging.
Selected prebuilt library labels expose these files through runfiles, link
inputs and `--output_groups=runtime_notices`, while their normal `DefaultInfo`
still contains only the library. Publication still needs a separate review of
the complete source/license inventory; these inputs do not certify that review.

## Capabilities and compatibility

An entry requires schema version 1, exact LLVM version and source SHA-256,
runtime build revision, target triple, explicit target OS/CPU constraints,
build profile, artifact inventory, download URL and archive SHA-256. Runtime
build policy changes must advance `RUNTIME_BUILD_REVISION` once relative to
the merged upstream baseline, not for each development iteration. This PR
introduces revision `1`; no earlier runtime assets have been published. Exact LLVM source
identity alone does not authorize reuse after changing build rules or patches.

`features` has `supported`, optional `unsupported`, `required`, and
`incompatible` lists. Unadvertised features never match. For example:

```json
{
  "supported": ["msan", "ubsan"],
  "unsupported": ["asan", "tsan"],
  "required": ["msan"],
  "incompatible": [["msan", "asan"], ["msan", "tsan"]]
}
```

This declares an MSan variant, not a generic library that becomes MSan-safe
when linked with an MSan runtime. Catalog metadata must describe tested
capabilities; it cannot make an unsupported source configuration work. Custom
LLVM source overrides disable indexed runtime reuse/publication; custom GCC
source overrides likewise disable it for libstdc++. Neither platform support nor
source identity can be established by a matching version number alone.

The manually dispatched runtime publication workflow stages and tests assets;
its optional publishing step creates a draft release. After publishing verified
assets, update the official index in a normal reviewed change. Portable layouts
and manifests can also help other toolchain projects consume the archives
without rebuilding them, or help their users migrate to hermetic-llvm. Such
reuse is a secondary benefit, not a required integration for this feature.

## Tests

```sh
bazel test //runtimes/prebuilt:catalog_tests \
  //prebuilt/runtimes:package_test //prebuilt/runtimes:produce_test \
  //prebuilt/runtimes:execute_test //prebuilt/runtimes:verify_libc_test
bazel test //tests/darwin_sanitizers:guard_test
python3 prebuilt/runtimes/integration_test.py \
  --llvm-version 23.1.2 --llvm-version 23.1.6
# Check the independent debug runtime policy in a separate workspace.
python3 prebuilt/runtimes/integration_test.py \
  --llvm-version 23.1.6 --runtime-optimization debug
# On macOS, build for the other CPU while running a native execution tool.
python3 prebuilt/runtimes/integration_test.py \
  --llvm-version 23.1.6 --cross-target
# On Linux; filters are optional and repeatable. Without them this runs the
# full library/sanitizer/compilation-mode/runtime-policy matrix.
python3 prebuilt/runtimes/linux_integration_test.py \
  --llvm-version 23.1.6 --library libcxx --library libstdcxx \
  --variant msan --mode opt --runtime-optimization optimized
# Build archives for an older deployment baseline, independently of exec tools.
python3 prebuilt/runtimes/linux_integration_test.py \
  --llvm-version 23.1.6 --glibc-version 2.17 --library libcxx \
  --variant default --mode opt --runtime-optimization optimized

# Linux: cross-build applications while actually executing a native build tool.
# Run on x86_64; foreign target programs are inspected, not executed.
python3 prebuilt/runtimes/linux_integration_test.py \
  --llvm-version 23.1.6 --target-cpu aarch64 \
  --library libcxx --library libstdcxx --variant msan \
  --mode opt --runtime-optimization optimized

# Linux: prove runtime-owned source lines survive static/shared archive import.
# This separate manual test hides producer files and disables external tools.
python3 prebuilt/runtimes/symbol_delivery_test.py --llvm-version 23.1.6

# Linux or macOS: prove Darwin runtime/dSYM UUIDs and isolated source lines.
# This checks symbol delivery; cross-built Darwin programs are not executed.
python3 prebuilt/runtimes/darwin_debug_test.py \
  --llvm-version 23.1.6 --target-cpu aarch64 --verify-compiler-rt

# Linux: bounded per-version/CPU static/shared and C++26 compilation matrix.
bash prebuilt/runtimes/gcc_matrix_test.sh /path/to/disk-backed-gcc-work
```

Bound the total workers/JVM heaps and serialize heavyweight checks on constrained
hosts, preferably using a Linux machine rather than a competing macOS VM. Do not place
build work in a RAM-backed `/tmp`. Packaging and staging stream large runtime
files instead of loading complete archives into memory. Fixture/packager unit
tests do not establish that the manual symbol or full GCC matrix has passed;
see the [verified scope and rollout requirements](../../plans/precompiled-runtime-catalogs.md#review-and-rollout-sequence).

The Darwin integration test builds real runtimes, serves them over local HTTP,
checks download policy and profile/feature/target mismatches, verifies the absence
of runtime compile actions on the prebuilt path, and executes ordinary, ASan and
UBSan clean, typed-exception and deliberately faulty consumers with both runtime
origins. Combined ASan+UBSan tests cover all four documented workarounds and
verify the loaded bytes of both sanitizer dylibs. Native checks clear ambient
DYLD search overrides and bound program execution. They run outside the Bazel
sandbox because they launch nested Bazel builds and a local HTTP server.
The `--cross-target` mode builds the application and ASan runtime for the other
macOS CPU, verifies their Mach-O architectures, and runs a separately configured
native build tool. It does not execute the cross-target program or claim native
sanitizer execution coverage for that CPU.

The Linux test builds actual libc++/libc++abi or version-selected libstdc++
libraries and headers, checks the source compile actions for the requested
ASan/MSan/debug options, executes source-linked consumers, downloads the resulting
archives and runs the consumers again. Static and shared C++ linkage both have
clean and deliberately faulty sanitizer programs; the loaded C++ library bytes
are checked rather than trusting a successful system-library substitution.
The prebuilt action graph must not compile the catalogued runtime sources.
Each origin also builds and executes a separate tool in the execution
configuration. Cross mode checks target ELF architectures but never executes
foreign target programs; only its native execution tool runs.
`--variant ubsan` checks signed-overflow diagnostics. `--verify-custom-profile`
also builds and selects tuned compiler-rt and C++ bundles for both target and
execution configurations, then runs static/shared consumers and the build tool.
Those custom test archives are not part of the generic release catalog.
Add `--with-ubsan` to an ASan or MSan case to verify the advertised combination:
the primary faulty program must report ASan/MSan, and a separate overflow
program must report UBSan. The publication workflow runs both the individual
and combined cases before uploading their shared runtime assets.
Tests use one process attempt by default. In Docker, MSan may fail before main
because seccomp blocks its attempt to disable ASLR for an incompatible randomized
address layout. The explicit local option `--msan-startup-attempts 8` retries only
that exact startup failure with a fresh randomized process; sanitizer findings,
program failures and exhausted retries still fail. Native publication CI does
not enable this workaround.
`results.json` records completed cases, including whether target programs
actually executed, their ELF CPU and checksums, loaded shared-library identity,
and independently executed build-tool receipts. Verified executable/library
copies remain under `verified-programs-*` so later configurations cannot
invalidate those checksums. Cross-build reports mark target execution false;
successful linking is not execution coverage. Staged archives and a release-URL
catalog are retained under `published/` only after successful verification.
The prepared manual workflow covers optimized/debug policies on both Darwin
and Linux CPU families before allowing its optional draft-release step. These
workflow definitions are not evidence of completed native runs.
On macOS, the separate Darwin symbol-delivery test also checks runtime-owned
source lines with Apple's `atos` and requires hiding the downloaded dSYM to
lose those lines. This does not establish execution support for every sanitizer
whose dSYM is packaged.

### Libc execution checks

#### Dynamic musl

Musl keeps fully static libc as its default. Shared C++ libraries and MSan
instead require `--@llvm//config:musl_linkage=dynamic`; C++ `linkstatic` remains
independent. The built-in Linux producers select the target libc ABI, not the
machine running Bazel. For musl, stage all three components:

```sh
python3 prebuilt/runtimes/produce.py --llvm-version 23.1.6 \
  --bundle @llvm//prebuilt/runtimes:compiler_rt_linux \
  --bundle @llvm//prebuilt/runtimes:cxxstdlib_linux \
  --bundle @llvm//prebuilt/runtimes:musl_linux \
  --bazel-option=--platforms=@llvm//platforms:linux_aarch64_musl \
  --bazel-option=--@llvm//config:musl_linkage=dynamic \
  --bazel-option=--@llvm//config:msan=true --output-dir /path/to/staged-runtimes
```

The libc bundle contains pinned musl 1.2.6 headers, static libc, shared
libc/loader and static/dynamic/PIE startup objects. Shared ELF files retain
executable archive permissions. Configure `musl_dynamic_linker` to the absolute
path where the selected `@llvm//runtimes/musl:musl_libc.so` will be deployed;
the default is musl's architecture-specific `/lib/ld-musl-*.so.1`. No build-cache
path is embedded automatically, `$ORIGIN` is invalid for the interpreter, and
the build does not install anything into the host filesystem. Deploy shared C++
libraries through their runfiles or an equivalent library-search layout too.

Execution tools independently use `host_musl_linkage`,
`host_musl_dynamic_linker` and their execution platform's libc/C++ constraints.
Application deployment paths never affect runtime archive compatibility or
runtime compilation. Static musl with MSan is rejected rather than silently
switching libc or suppressing MSan's static-linking guard. Musl catalog
capabilities are limited to ordinary and MSan profiles; glibc's ASan/UBSan
claims are not copied to musl.

```sh
python3 prebuilt/runtimes/musl_integration_test.py --llvm-version 23.1.6 \
  --work-dir /path/to/musl-verification
```

This test builds normal Bazel applications, stages and downloads all required
runtimes over local HTTP, disables source fallback, and rejects compilation of
the catalogued musl, C++ and compiler-rt/symbolizer implementations. Small host
toolchain wrappers, consumer header-module PCMs and the separate glibc host's
ABI stubs/nonshared support remain source-generated; they are not catalog
payloads. It exercises libc++ and libstdc++, static/shared C++ linkage,
threads/TLS, allocation, streams and typed exceptions. MSan faults occur inside
a worker thread and must resolve to `read_memory` and `fault.cc` through the
internal symbolizer, with external tools disabled. It verifies the actual ELF
interpreter and loaded C++ library bytes. Loader deployment stays in the test's
explicit directory; there are no manual application relinks or host `/lib`
writes. It also executes fully static applications and bootstrap tools, verifies
that dynamic bootstrap tools retain their deployment interpreter, and runs an
independently configured glibc/libc++ execution tool under both runtime origins.
See the [initial revision-1 results](../../plans/precompiled-runtime-catalogs.md#initial-native-arm64-verification-dynamic-musl-runtime-revision-1)
and the [current platform verification](../../plans/precompiled-runtime-catalogs.md#current-native-platform-verification).
The existing bounded Docker startup retry option is explicit; native
tests default to one attempt and never retry sanitizer findings.

#### Recorded verification

For the exact executed combinations and known failures, see the plan's
[current verification and scope](../../plans/precompiled-runtime-catalogs.md#review-and-rollout-sequence).
Native Linux arm64 verification includes all 24 scoped glibc cases under
optimized/debug policies and 38 musl checks under the optimized policy, with
both C++ libraries, source/downloaded consumers and independent build tools.
See the [native arm64 results](../../plans/precompiled-runtime-catalogs.md#linux-arm64-native-source-archive-and-consumer-matrix)
for retained-byte/checksum evidence and the limits of these claims.
In particular, current Darwin bundles contain compiler-rt, not C++ libraries:
applications use SDK shared libc++. ASan and UBSan individually pass the C++
exception probe. Their combination with LLD and exceptions enabled hits
[LLVM #224309](https://github.com/llvm/llvm-project/issues/224309), with both
source and downloaded runtimes. The toolchain now rejects that unsafe
configuration during compilation. Select `--@llvm//config:darwin_linker=apple`,
disable exceptions, or disable only UBSan's `function` check; see
[the macOS sanitizer configuration guide](../../README.md#macos-sanitizers-and-c-exceptions)
for exact options and tradeoffs. Archive origin does not change this restriction.
The Darwin integration harness checks the diagnostic and exercises all three
workarounds with both runtime origins, including deliberate sanitizer findings
and typed catches where exceptions remain enabled. The older musl rows record
the former static-only application policy; dynamic-musl coverage is recorded
separately rather than relabeling the earlier feasibility experiment.

`--glibc-version` controls the integration test's target platform; its normal
execution still uses the test machine's installed libc. To establish deployment
compatibility, additionally extract the target archives into an audit directory
and run their clean consumers with an isolated matching glibc loader and libc:

```sh
python3 prebuilt/runtimes/verify_libc.py glibc \
  --maximum 2.17 --loader /path/to/glibc-2.17/lib64/ld-2.17.so \
  --libc-dir /path/to/glibc-2.17/lib64 --scan /path/to/target-archives \
  --binary /absolute/path/to/clean --binary /absolute/path/to/clean_dynamic \
  --expected-output 'libc++'
```

The helper verifies the libc's running version, audits imported `GLIBC_*`
versions in all shipped ELF files and the loaded dependency closure, rejects
host-library substitutions, then executes the consumers with eager symbol
binding (`LD_BIND_NOW=1`). Pass only the target
archives, not archives for execution tools with a different libc baseline.
This tests an old userspace on the current kernel, not old-kernel compatibility.
For an MSan profile, also require an actual uninitialized-memory diagnostic
with external symbolization disabled. Use `--direct` with executable copies
whose ELF interpreter names the isolated loader. Explicitly invoking the loader
makes `/proc/self/exe` name the loader and misattributes sanitizer stack frames.
Prepare adjacent copies to preserve their original library search paths:

```sh
ln -s /path/to/glibc-2.17/lib64/ld-2.17.so /tmp/ld217.so
task_bin=/absolute/path/to/bazel-bin
for program in clean clean_dynamic fault; do
  cp "$task_bin/$program" "$task_bin/$program.glibc217"
  chmod u+w "$task_bin/$program.glibc217"
  patchelf --set-interpreter /tmp/ld217.so "$task_bin/$program.glibc217"
done
```

Use a fresh short alias and leave RPATH unchanged; this avoids unnecessarily
rearranging the ELF for the old loader. Add `--direct` to the glibc verification
command, use the `.glibc217` copies for `--binary`, and add
`--msan-fault /absolute/path/to/fault.glibc217`. The helper verifies the actual
ELF interpreter before execution and supplies the isolated libc directory.
The same explicit `--msan-startup-attempts 8` Docker workaround is available;
the default remains one attempt, and real findings are never retried.

For musl, build `//:clean` in the generated integration-test consumer workspace
with `--platforms=@llvm//platforms:linux_aarch64_musl` (or the x86_64 platform)
and `--@llvm//config:runtime_allow_download=false`, then run:

```sh
python3 prebuilt/runtimes/verify_libc.py musl-static \
  --binary /absolute/path/to/clean --expected-output 'libc++'
```

This requires a fully static ELF with no interpreter, shared dependencies or
glibc version requirements and executes it. The musl-configured source build
establishes which libc was linked; static ELF inspection alone cannot do that.
Ordinary musl/libc++ and GCC 17.0.0 libstdc++ source consumers have both been
executed on Linux aarch64. For the GNU library, select a platform containing
`@llvm//constraints/libc:musl` and the desired `libstdcxx.<version>` constraint,
and use `--expected-output 'libstdc++'`. This static-source check alone does not
establish downloaded-runtime or sanitizer support; those have their own
[dynamic-musl round trip](#dynamic-musl). The source fixes supply musl's headers to the
C demangler, keep the LFS probe consistent with normal consumers, and guard
the symbolizer's `pread64` interceptor with LLVM's platform policy.

The executable regressions in `e2e/rules_cc` exercise demangling, streams and
typed exceptions with both libraries; the libc++ case also compiles the real
embedded-symbolizer wrapper against musl:

```sh
cd e2e/rules_cc
bazel test //:musl_libcxx_runtime_test //:musl_libstdcxx_runtime_test
```

Musl/MSan with static libc is rejected during analysis with
`UNSUPPORTED MSAN CONFIGURATION`, rather than compiling everything and failing
at LLVM's deliberate `_DYNAMIC` guard. Select
`--@llvm//config:musl_linkage=dynamic` and deploy its matching loader to enable
MSan without silently changing the application's libc linkage.
[MSan does not support fully static executables](https://clang.llvm.org/docs/MemorySanitizer.html#limitations),
including static PIE. This restriction is about libc linkage, not static versus
shared C++ libraries.

The missing glibc 2.17/GCC 17.0.0 MSan case now passes the complete
source/archive/download/strict-consumer test, including its execution tool.
The downloaded static/shared C++ consumers also ran under isolated glibc 2.17;
all 17 shipped/loaded ELF files passed the ABI audit, loaded C++/unwind libraries
matched the archives, and the deliberate fault was symbolized internally.

Shared musl includes compiler builtins and uses upstream's `dynamic.list`
binding policy so loader relocation cannot prematurely enter MSan interceptors.
The normal Bazel application and producer paths now implement the matching
libc, loader, CRT and C++ selection; no manual relink is needed. See
[musl support and limitations](../../plans/precompiled-runtime-catalogs.md#musl-msan-support-and-limitations).

Regression coverage additionally checks early rejection for both C++ libraries,
that runtime-building stages and host-only MSan do not incorrectly reject a
target, and musl's actual shared-link arguments and declared linker inputs:

```sh
cd e2e/rules_cc
bazel test //:musl_libcxx_msan_rejected_test //:musl_libstdcxx_msan_rejected_test \
  //:musl_msan_runtime_stage_test //:musl_host_msan_target_args_test \
  //:glibc_msan_args_test //:musl_shared_link_policy_test
```
