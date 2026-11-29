# Precompiled runtime catalogs: design and implementation plan

Status: prototype.

No runtime assets have been published. This prototype is for draft review;
publication and production acceptance remain separate gates.

This document records the motivation, agreed design, current implementation,
verification evidence, and work remaining before publication. It is not a claim
that every described platform or sanitizer is supported. The current usage
reference is [Precompiled runtimes](../runtimes/prebuilt/README.md).

## Motivation

hermetic-llvm builds runtime libraries from source to match the selected target,
C++ library, and instrumentation. That is flexible, but rebuilding common runtime
configurations is expensive, especially when sanitizer support also requires an
instrumented C++ standard library.

An optional precompiled runtime catalog can accelerate those builds without
replacing the source build system. Projects should be able to use a conservative
official catalog, provide their own catalog, combine catalogs explicitly, or
disable runtime downloads entirely. A missing compatible archive should normally
fall back to the existing source build.

The feature serves hermetic-llvm and its users. Portable archive layouts and
manifests also let other projects determine how to consume these runtimes
without depending on hermetic-llvm's Bazel rules. That reuse is a useful
secondary benefit, not a project-specific integration requirement or an
acceptance gate here. It may also make it easier for users of other toolchains
to adopt hermetic-llvm while reusing familiar runtime artifacts.

## Goals and non-goals

Goals:

- Preserve the existing runtime target labels and providers.
- Select runtimes for each configured target, including tools built for an
  execution platform.
- Distinguish C++ library families, versions, ABI requirements, and sanitizer
  instrumentation.
- Support project-owned catalogs before promising broad official coverage.
- Make download and source-fallback policy explicit and independently testable.
- Keep published assets immutable, checksummed, and reproducibly packaged.
- Describe tested feature capabilities, not merely files present in an archive.
- Provide portable manifests and directory layouts for non-hermetic-llvm users.

Non-goals for the initial implementation:

- Publishing every platform, library, sanitizer, optimization, and CPU-tuning
  combination.
- Inferring compatibility from matching major LLVM versions alone.
- Applying arbitrary application compiler/linker flags to runtime builds.
- Making an unsupported source configuration work through catalog metadata.
- Making all third-party application dependencies sanitizer-safe.
- Shipping an SDK or complete sysroot inside every runtime archive.
- Publishing assets, changing releases, or creating upstream PRs automatically
  as part of local development.

## Agreed policy: small defaults, explicit customization

The correctness-critical dimensions are target and ABI compatibility, C++ library
selection, and required sanitizer instrumentation. These deserve first-class
selection and testing.

Optimization and debug settings are useful runtime policies, but an application
built with `-O0 -g` does not inherently need an unoptimized runtime. Ordinary
application `dbg`, `opt`, and `fastbuild` configurations should be able to share
the same compatible default runtime profile.

The intended generic offering is conservative optimized runtimes with useful
debug information, plus an optional debug runtime policy for debugging runtime
code itself. Debug-symbol production and delivery need explicit verification;
the current prototype does not establish that every optimized bundle satisfies
that intended symbol policy.

CPU tuning, LTO, hardening, and unusual compiler/linker flags belong in explicit
custom profiles. Official releases should not publish their Cartesian product.
Application flags remain separate from runtime build options.

Two different concepts must not be conflated:

- Build provenance records the effective settings used to produce an archive.
- Compatibility selection decides which of those settings a consumer requires.

Recording a flag is not, by itself, a reason to reject a runtime built with a
different application configuration. Conversely, settings that affect actual
runtime ABI, instrumentation, or minimum instruction set must not be ignored.
Any normalization must follow the effective runtime build policy, not guess that
arbitrary flags are interchangeable.

### Current implementation differs from this policy

The prototype currently compares the complete `build_profile` exactly. It
includes application compilation mode, normalized Bazel features, and captured
native options as well as explicit runtime options and runtime optimization
policy. This is deliberately conservative, but over-partitions some ordinary
builds and makes the publication matrix larger than the agreed design requires.

Before stabilizing the API, separate provenance from compatibility and normalize
settings that the runtime boundary makes equivalent. Add tests proving that
ordinary application build modes can share a runtime when the effective runtime
configuration is unchanged. Preserve distinctions for explicit runtime profiles
and genuine ABI/instrumentation differences. Do not simply remove fields from
the matching key without those tests.

Explicit custom options record strings, not automatic content fingerprints for
files they reference. Project-owned recipes must declare and version those
inputs. Recording native split-debug or coverage settings also does not prove
that every auxiliary debug/coverage artifact is delivered; verify that payload
before publishing such profiles. Native FDO inputs remain source-only as
described below.

## Selection belongs to each configured binary

There is no single host/target runtime choice for an entire Bazel invocation.
For example:

```text
Build graph
├── Generated build tool: execution configuration
│   └── Runtime for the execution platform and that tool's sanitizer/C++ settings
└── Application: target configuration
    └── Runtime for the target platform and the application's sanitizer/C++ settings
```

A build targeting aarch64 on an x86_64 execution platform may therefore need
both x86_64 and aarch64 runtimes. Even with identical CPUs, an ordinary build
tool and an MSan application can require different C++ runtime variants.

The execution platform is not necessarily the machine running Bazel. Runtime
selection must use Bazel's configured platform and settings, not Python's host
CPU, the repository-rule host, or a module extension's execution environment.

The producer's `_execution` bundles use an actual `cfg = "exec"` dependency.
They must not simulate an execution configuration merely by forcing `-c opt`.
Actual execution transitions also determine the platform and `host_asan` /
`host_msan` settings.

Strict no-fallback builds need entries for all runtime configurations used by
the graph, including execution dependencies. A target archive is not a substitute
for a missing execution archive. Full positive cross-compilation verification
remains a release gate; rejecting a wrong-CPU archive is not equivalent proof.

### Libc implementation and deployment baseline

The target libc is a compatibility dimension, not the build host's installed
library. Existing hermetic-llvm platforms can select a minimum glibc ABI, for
example `--platforms=@llvm//platforms:linux_x86_64_gnu.2.17`. Source builds use
the selected headers and version-compatible link-time stubs. A newer build
host does not, by itself, require a newer target glibc.

Every shipped target dependency must honor that baseline, including compiler-rt,
the C++ library, libunwind, and any standalone symbolizer intended to run on the
target. The current catalog matches glibc constraints exactly: a `gnu.2.28`
archive cannot satisfy `gnu.2.17`. A missing old-baseline archive means building
for that baseline under the configured fallback policy, or failing; it must not
mean using a newer archive and hoping the deployment system can load it.

An old-baseline support claim needs both inspection of required `GLIBC_*`
versions across the shipped ELF dependency closure and execution on the old
glibc. Scanning only the application misses requirements in shared runtimes.
Kernel and minimum-ISA requirements remain independent; testing an old userspace
container on a new kernel does not prove old-kernel compatibility. The current
Linux sanitizer integration defaults to glibc 2.28. The explicit 2.17
verification below covers specific cases, not every prebuilt profile.

The underlying toolchain also supports musl platforms such as
`@llvm//platforms:linux_x86_64_musl`, normally with fully static executables.
The runtime producers distinguish musl through target constraints and package
its libc/loader, headers and startup objects separately from compiler-rt and
the C++ runtime. Musl has its own feature claims and executable tests; neither
glibc archives nor glibc sanitizer support substitute for them.
The GNU C++ port also has musl target configurations. Its build dependencies
now include the selected musl headers, including for the C demangler, and its
large-file probe no longer enables aliases that ordinary consumers cannot see.
An ordinary GCC 17.0.0 libstdc++ source consumer has built and executed on
Linux aarch64/musl 1.2.6. Dynamic libc is now explicitly selectable for ordinary
shared-C++ and MSan configurations; its current execution evidence is separate
from the earlier static-only and manual-link probes below.
Other libc implementations likewise need actual
toolchain/sysroot integration before catalog entries can provide useful support.

First-class musl support requires configurable source release/identity, libc ABI,
static versus dynamic linkage, and loader/sysroot/CRT policy, independently for
target and execution configurations. Its recipes must account for libc itself,
headers, start files and loader where needed, in addition to the C++ library,
unwinder and sanitizer runtimes. Capability declarations must distinguish tested
linkage/sanitizer combinations; a different libc must never be a silent fallback.
The core still pins musl's source release to 1.2.6. It now exposes independent
`musl_linkage`/`host_musl_linkage` controls, plus target/exec interpreter paths.
Static remains the default; dynamic libc does not require dynamic C++ linkage.
Runtime construction always produces shared libraries against shared musl and
clears application interpreter paths, while preserving source fallback policy.

Generation uses the existing configuration layers rather than a second,
potentially contradictory libc selector:

| Generation input | Configuration |
| --- | --- |
| Target CPU, libc implementation and deployment baseline | Target platform constraints, passed with `--platforms`. |
| Build-tool CPU and libc baseline | Execution platform constraints, selected independently. |
| libc++ or a particular libstdc++ version | The relevant platform's C++ library constraint. |
| Target and build-tool instrumentation | Sanitizer and host-sanitizer settings in their respective configurations. |
| Explicit optimization, debug and custom flags | A `runtime_profile`, not incidental application flags. |
| Runtime files and supported feature combinations | Project-owned `runtime_bundle` recipes and their capability declarations. |
| Linkage, loader and sysroot/CRT policy | Explicit musl target/exec linkage and deployment paths, with matching packaged libc/CRT; source release remains pinned. |

The producer forwards these through `--workspace`, repeatable `--bundle`, and
repeatable `--bazel-option` arguments. This supports project-specific generation
without claiming that every represented libc/profile is already implemented or
verified. In particular, adding a musl constraint to metadata does not implement
musl source support, and labeling an archive `gnu.2.17` does not replace baseline
verification.

## Public controls

Both boolean settings default to `true`:

| Setting | Meaning |
| --- | --- |
| `--@llvm//config:runtime_allow_download` | Allow selection and fetching of runtime archives. |
| `--@llvm//config:runtime_allow_source_fallback` | Allow a source build when no compatible prebuilt exists. |

Their combined behavior is:

| Download | Source fallback | Behavior |
| --- | --- | --- |
| `false` | either | Use source runtimes; do not fetch runtime archives. |
| `true` | `true` | Use a compatible archive, otherwise build from source. |
| `true` | `false` | Require a compatible archive; fail analysis when missing. |

These controls do not disable compiler, source, module, or SDK downloads. They
also do not promise that every source-fallback configuration is supported by the
underlying runtime build.

A selected archive's download or checksum failure is a hard error. Source
fallback handles an absent compatible entry, not corruption or a failed download.
Otherwise a broken release could silently change a build's implementation.

Existing runtime policy remains separately selectable:

```text
--@llvm//config:runtimes_optimization_mode=optimized
--@llvm//config:runtimes_optimization_mode=debug
--@llvm//config:runtime_profile=//toolchains:my_runtime_profile
```

The producer and consumer must use the same requested runtime policy. Current
exact matching also distinguishes application compilation modes; the earlier
policy section describes why that needs refinement.

## Catalog ownership and composition

An already configured hermetic-llvm consumer can select its own catalog in the
root `MODULE.bazel`:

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

Export the file from `toolchains/BUILD.bazel`:

```starlark
exports_files(["runtime-catalog.json"])
```

The minimal valid catalog contains no entries:

```json
{"schema_version": 1, "archives": []}
```

`inherit = False` excludes the official index. The default, `True`, composes
project entries with the official index. Multiple index tags can compose
additional files; any root tag disabling inheritance excludes the official
index for that composition. Only the root module chooses indexes for the build.

The checked-in official index is currently empty. It must not advertise assets
until their public URLs and checksums refer to verified, published files.

Composition is not an arbitrary last-entry-wins override system. Conflicting
archive IDs and overlapping selectors detected by validation are rejected;
selection must not depend on catalog order. Consumers needing replacements
should use an exclusive catalog. Extend overlap tests as new selector dimensions
are introduced rather than assuming the current validator is a general solver.

Stable `@llvm//...` and `@platforms//...` labels retain their usual meaning.
Owner-relative `//...` constraint and setting labels resolve in the module
containing the catalog. Referenced targets must be visible to the generated
repository, normally with public visibility. Profiles used outside their
defining package need suitable visibility too.

## Metadata and archive contract

The prototype uses schema version `1`. Each catalog entry describes one archive
and its runtime artifacts:

| Field | Purpose |
| --- | --- |
| `id` | Immutable filename-safe archive identity. |
| `llvm_version`, `llvm_source_sha256` | Exact indexed LLVM release and source identity. |
| `build_revision` | Revision of runtime build rules and packaging policy. |
| `component`, `variant` | Producer component and declared variant. |
| `target_triple`, `constraint_values` | Target identity, OS/CPU, and required ABI/library constraints. |
| `flag_values` | Additional required project build-setting values. |
| `build_profile` | Effective runtime build/profile metadata; currently matched exactly. |
| `features` | Supported, required, unsupported, and incompatible feature declarations. |
| `artifacts` | Facade keys mapped to archive-relative paths and artifact kinds. |
| `url`, `sha256` | Archive location and mandatory content verification. |
| `strip_prefix` | Optional archive extraction prefix. |

This PR introduces runtime build revision `1`; upstream `main` has no runtime
catalog revision yet. Advance the revision once relative to the merged upstream
baseline when a later PR makes released runtimes incompatible, not once per
development iteration. The exact LLVM version is not sufficient after changing
runtime build rules or patches. Schema and runtime build revisions serve
different purposes.

Older verification sections retain the local prototype's historical revision
numbers to identify their original artifacts accurately. None was published;
those test snapshots are not release revisions and are not relabeled as proof
of the final revision-1 implementation.

Artifact kinds are `static`, `shared`, `file`, and `directory`. Static/shared
imports expose the appropriate C++ linking providers; shared libraries also
preserve `CcSharedLibraryInfo`. Header directories retain `DirectoryInfo`.
Runtime CRT archive facades must retain their linking providers rather than
being reduced to plain filegroups.

The archive contains a `runtime.json` manifest and ordinary installed files,
without absolute Bazel execroot paths or dependencies on local source symlinks.
For example, Linux bundles use the following layout:

```text
runtime.json
lib/clang/<major>/lib/<target-triple>/...
lib/clang/<major>/include/...
lib/libc++.a                         # libc++ variant, when present
lib/libstdc++.a                      # libstdc++ variant, when present
include/...
```

The example combines possible components; not every archive contains every
path. Consult its artifact inventory. Darwin compiler-rt uses the corresponding
`lib/clang/<major>/lib/darwin/` layout. Derived GNU linker filenames and shared
soname aliases reuse their selected base artifacts instead of requiring duplicate
catalog entries.

Packaging normalizes tar ordering, timestamps, ownership, and gzip metadata.
That makes packaging deterministic for identical inputs; it is not proof that
compiling the inputs is reproducible across arbitrary build environments.
The packager records profile/compatibility digests, appends a compatibility
digest to the asset ID, and calculates the finished archive's SHA-256. The
external catalog carries that archive checksum; an embedded manifest cannot
contain the checksum of the final archive containing itself.

Portable files and manifests make external consumption possible, but do not
remove ABI checks or provider/layout adaptation required by another toolchain.

## Sanitizers and C++ libraries

An archive must state what it supports, including combinations. A file named
`libclang_rt.tsan...` being present does not establish working TSan support.
Unadvertised features do not match.

For example, this capability fragment describes an MSan-compatible variant:

```json
{
  "supported": ["msan", "ubsan"],
  "required": ["msan"],
  "unsupported": ["asan", "tsan"],
  "incompatible": [["msan", "asan"], ["msan", "tsan"]]
}
```

It is a fragment, not a complete catalog entry. `required` prevents use of this
instrumented variant as an ordinary C++ library. `supported` limits requested
features, and `incompatible` excludes listed combinations even when their
individual features are supported. Capability metadata must follow executable
verification, not anticipate it.

MSan needs appropriately instrumented C++ dependencies, not merely the MSan
support archive. libc++/libc++abi and GCC libstdc++ must be built and tested as
separate variants. Their headers, ABI support, and static/shared libraries must
match. Selecting one family must never silently substitute the other.

Current libstdc++ metadata requires an exact declared GCC version and an explicit
libc ABI constraint. libc++ entries require the libc++ constraint and exact LLVM
source/build identity. ABI-changing library options, including special debug
library modes, need their own explicit compatibility representation before
being advertised. Ordinary `-g` is not a C++ library debug ABI selection.

The prototype's initial producer coverage is:

| Producer | Declared platform coverage | Declared capability scope |
| --- | --- | --- |
| `compiler_rt_darwin` | macOS arm64 and x86_64 | ASan, UBSan, and their combination. |
| `compiler_rt_linux` | Linux glibc aarch64 and x86_64 | Compiler-rt providing ASan, MSan, and UBSan. |
| `cxxstdlib_linux` | Linux glibc aarch64 and x86_64 | libc++/libc++abi or version-selected libstdc++; ordinary, ASan, and MSan C++ variants, with LLVM libunwind. |

Declared producer coverage is not the same as completed verification or a
published support promise. Linux C++ capability metadata also permits UBSan
consumers; it does not assert that every C++ runtime implementation function is
itself UBSan-instrumented. LLVM libunwind retains its independent source policy.
Compiler-rt support libraries are not built by indiscriminately applying their
own application sanitizer to them.

TSan, LSan, CFI, and the other recognized runtime feature settings do not gain
prebuilt support merely because the schema knows their names. Verify, package,
and explicitly advertise each supported combination before enabling it. There
is no initial MSan claim for macOS/Windows, no Windows runtime producer, and no
initial Linux musl runtime producer.

## Explicit custom runtime profiles

Application `--copt`, `--cxxopt`, `--conlyopt`, `--linkopt`, and their host
counterparts remain cleared at the source runtime boundary. Customization is
deliberate and separate:

```starlark
load("@llvm//runtimes/prebuilt:profile.bzl", "runtime_profile")

runtime_profile(
    name = "x86_64_v3_runtimes",
    copts = ["-march=x86-64-v3", "-mtune=znver4", "-g"],
    cxxopts = [],
    conlyopts = [],
    linkopts = [],
    visibility = ["//visibility:public"],
)
```

Select it through `--@llvm//config:runtime_profile=//toolchains:x86_64_v3_runtimes`.
Options are ordered lists, support `select()`, and are not shell-split. Spelling,
order, and duplicates are retained. Component-required options still apply and
may override a supplied option. For example, the debug runtime policy does not
remove compiler-rt sanitizers' required optimization policy.

CPU tuning is opt-in, not automatic CPU feature discovery. A profile requiring
an instruction set must only be selected for compatible targets. Use
architecture-dependent `select()` branches when execution and target CPUs differ.
Exact custom profile matching is initially preferable to guessing equivalence
between different CPU, LTO, or ABI-affecting flags.

Custom profiles and prebuilt profile verification require Bazel's rule extension
APIs, available in supported Bazel 8+ configurations. The generic source profile
remains available without them. An arbitrary `cc_args_list` without profile
metadata is source-only, not silently treated as the generic profile.

Opaque native options and FDO inputs without content fingerprints are also
source-only. A profile filename or opaque object's string representation does
not establish input identity, so publication rejects those profiles. Current
custom LLVM source overrides disable indexed runtime matching/publication;
custom GCC source overrides do the same for libstdc++ entries. Supporting
patched-source catalogs requires an explicit source-identity contract rather
than bypassing those checks.

## Implementation structure

- [`extensions/runtime_prebuilts.bzl`](../extensions/runtime_prebuilts.bzl)
  reads root-selected indexes, validates them, filters source/build identity,
  declares lazy checksummed archives, and generates the selection repository.
- [`runtimes/prebuilt/catalog.bzl`](../runtimes/prebuilt/catalog.bzl)
  owns schema validation and pure capability/profile matching helpers.
- [`runtimes/prebuilt/profile.bzl`](../runtimes/prebuilt/profile.bzl)
  applies explicit runtime options and captures effective profile metadata.
- [`runtimes/prebuilt/features.bzl`](../runtimes/prebuilt/features.bzl)
  evaluates configured feature/profile predicates.
- [`runtimes/prebuilt/defs.bzl`](../runtimes/prebuilt/defs.bzl)
  keeps stable facades while selecting prebuilt, source, or a loud missing-runtime
  diagnostic.
- [`runtimes/prebuilt/import.bzl`](../runtimes/prebuilt/import.bzl)
  reconstructs library providers for imported files.
- [`prebuilt/runtimes/defs.bzl`](../prebuilt/runtimes/defs.bzl) and
  [`bundles.bzl`](../prebuilt/runtimes/bundles.bzl) declare source-built bundles,
  target layouts, inventories, and actual execution-configured bundles.
- [`prebuilt/runtimes/package.py`](../prebuilt/runtimes/package.py) and
  [`produce.py`](../prebuilt/runtimes/produce.py) create deterministic packages,
  verify hashes, and stage immutable catalogs without uploading them.
- [`runtime-prebuilts.yml`](../.github/workflows/runtime-prebuilts.yml)
  proposes manually dispatched verification and an optional draft-release step.

Runtime source fallbacks receive the same explicit runtime profile as prebuilt
selection. The consumer must not silently obtain a differently configured
runtime just because no archive matched.

## Independent source-build correctness fixes

These changes were exposed by verification and should be separately reviewable
prerequisites, not disguised as catalog-specific naming cleanup. They remain in
the same uncommitted checkout today; separate commits/PRs have not been created.

### GCC runtime sanitizer inheritance

The ordinary static/shared runtime wrappers clear sanitizer settings. GCC's C++
runtime targets previously used those wrappers, losing requested ASan/MSan
instrumentation on their source dependencies.

The GCC targets now use upstream's `cxxstdlib` policy wrappers for libstdc++,
libsupc++, and libstdc++fs, just like libc++ and libc++abi after upstream #1008.
They preserve requested ASan/MSan settings; they do not enable sanitizers for
ordinary builds, and other sanitizer settings retain the existing runtime
policy. The prototype no longer introduces a competing set of wrapper names.

Regression checks must cover actual compile actions and executable consumers,
not only the names of selected rules. This fix is needed for source builds even
when runtime downloads are disabled.

### Embedded symbolizer exception-personality isolation

The embedded sanitizer symbolizer has a private libc++abi exception personality.
Native code generation can create a weak `DW.ref.__gxx_personality_v0` COMDAT
after IR internalization. Its collision with application references can route
GNU C++ exception handling through the symbolizer's private personality.

The prototype isolates that generated reference with llvm-objcopy. The regression
consumer throws `std::runtime_error` and catches it through `std::exception`,
including with an MSan libstdc++ runtime. A successful program without exceptions
would not exercise this failure. Review this independently from catalog lookup
and retain the runtime build-revision distinction for fixed artifacts.

### Complete symbolization and unwinding closure

On Linux, the compiler-rt ASan, MSan and standalone UBSan libraries already
contain the native internal symbolizer object. Packaging those complete static
or shared runtimes therefore archives the symbolizer too; downloading them must
not rebuild LLVM's symbolizer sources or redo their private full-LTO link.
The symbolizer uses its own unsanitized, private libc++/libc++abi, irrespective of
the application's standard library or instrumentation. This code executes
inside the application, so it must match the runtime's target platform.

The Linux regression now requires function names and source locations from
downloaded sanitizer runtimes with external symbolization explicitly disabled
and an empty `PATH`. It also rejects runtime compilation and private symbolizer
compile/internalization actions anywhere in the prebuilt consumer dependency
graph. Checking only a C++ library facade is insufficient for this guarantee.

A standalone `llvm-symbolizer` executable is a different artifact. The current
Linux embedded-symbolizer route does not require that binary. If another route
needs one, declare and archive it and its runtime dependencies explicitly,
selecting the platform where it actually runs. A cross-built application's
on-device symbolizer and a build-host offline symbolizer are not interchangeable.
Do not silently depend on a tool found on `PATH`, or on a source-built tool
outside the prebuilt contract. Darwin symbolization still follows the existing
platform tooling; the Linux regression does not establish a hermetic Darwin
standalone-symbolizer delivery path.

The Linux C++ bundles include both static and shared LLVM libunwind for either
C++ library family. Hermetic consumers need an ABI-compatible unwinder supplied
by the toolchain, not necessarily a fresh compilation: download a matching
archive, or compile only when the configured fallback policy allows it.
libunwind keeps its existing low-level sanitizer policy and must not be described
as MSan-instrumented merely because the C++ bundle is. On macOS, normal consumers
use the platform's C++/unwind runtime instead of substituting this Linux bundle.

### Stable generated-source paths

Generated AArch64 LSE assembly and GNU C++ sources/headers can embed
`bazel-out/<configuration>/bin/...` paths. Equivalent runtime configurations
can have different Bazel configuration IDs. Immutable staging exposed this
first in assembly DWARF, then in four GNU C++ libraries when adding UBSan to an
otherwise identical debug MSan profile. Headers and archive metadata matched;
the libraries differed in DWARF and filename-derived diagnostic strings.

Runtime C, C++, Objective-C, Objective-C++, and preprocessed assembly now map the
configured binary-output directory to a stable `generated` prefix with
`-ffile-prefix-map`. Debug-only mapping is insufficient: `__FILE__` and anonymous
types in `__PRETTY_FUNCTION__` can retain configuration paths in runtime data.
An LLVM 23.1.6 probe with two differently named generated-source directories
produced byte-identical binaries with the combined mapping.

The mapping retains debug information and logical source filenames. It applies
independently of optimization policy so custom profiles enabling `-g` receive it
too, and changes neither ordinary application compilation nor the MSVC driver
route. The Linux regression checks actual assembly/C++ arguments, checks that
all generated GNU source/header roots are mapped, and rejects this runtime-only
mapping on application compile actions. Staging debug MSan with and without
UBSan must produce identical same-profile archives; that comparison is retained,
not bypassed by allowing overwrites.

Revision `4` introduced assembly debug-path normalization. Revision `6` extends
it to all runtime source compilation and filename-derived diagnostics; old
revision-4/5 assets remain intact.

Revision `7` adds the musl C-header dependency and corrects GCC's large-file
probe to match upstream, and patches the embedded symbolizer to respect
`SANITIZER_INTERCEPT_PREAD64`. Existing revision-6 archives remain intact but
cannot satisfy revision-7 requests; source/build-policy changes require newly
generated assets, not silently reusing the previous recipe.

Revision `8` integrates upstream #1010's fixed internal-symbolizer linkmode.
Static and shared sanitizer runtimes now share the same configured symbolizer
build, while retaining the prototype's personality isolation. Revision-7
archives and their verification evidence are preserved; they are not relabeled
as revision-8 artifacts.

### Upstream HEAD integration

The draft is based on upstream `0c60b89077114cc92cc9385d823b9fce1a75b042`.
The detailed runtime execution evidence below was collected on the earlier
`9a8861b98d7dd1e9aa96b442af6eef6995270aa3` base with recipe revisions `5` to
`7`. Its coverage is recorded separately; rebasing does not establish a new
full integration matrix for revision `8`.

After the rebase, all nine focused catalog/tooling targets and the repository's
`//internal_tools:buildifier.check` pass on Bazel 9.3.2. All eight Linux
musl/MSan regression targets also pass, including both ordinary executable
consumers. These focused reruns are not a completed post-rebase runtime
integration matrix.

| Upstream PR | Implication for this prototype |
| --- | --- |
| [#998: bootstrap packages](https://github.com/hermeticbuild/hermetic-llvm/pull/998) | Already in the original base. Minimal stage-0 consumers register the normal hub; source-built compiler stages must explicitly register the bootstrap package. Building runtime sources does not itself select a source-built compiler. |
| [#1007: CRT object labels](https://github.com/hermeticbuild/hermetic-llvm/pull/1007) | Already in the original base. Preserve the public individual start-object labels as well as the existing archive labels; catalog imports must not collapse away their link-order contract. |
| [#1008: libc++abi ASan policy](https://github.com/hermeticbuild/hermetic-llvm/pull/1008) | Now integrated. Reuse the upstream `cxxstdlib` wrappers for GCC, retain private-symbolizer ASan suppression and the single instrumentation inventory, and recheck static/shared ASan libc++abi and sanitizer consumers. |
| [#1010: shared symbolizer build](https://github.com/hermeticbuild/hermetic-llvm/pull/1010) | Integrated in the draft rebase. Preserve its fixed runtime linkmode alongside the prototype's personality isolation; bump the runtime recipe to revision `8`. |
| [#1012: MinGW COFF timestamps](https://github.com/hermeticbuild/hermetic-llvm/pull/1012), [#1013: MSVC ThinLTO timestamps](https://github.com/hermeticbuild/hermetic-llvm/pull/1013) | Inherited unchanged from the new base. These do not establish Windows prebuilt-runtime support. |

Revision `5` distinguishes artifacts rebuilt with #1008's corrected ASan
libc++abi policy. Previously staged revision-4 assets remain intact; metadata
must not relabel them as corrected artifacts.

The #1007 review also exposed a bypass in the prototype's linker resource
directory: it referenced source CRT objects directly. Linux bundles now archive
individual `crtbegin`/`crtend` ELF objects as well as the legacy `.a` forms, and
driver-visible `crtbeginS.o`, `crtbeginT.o`, and `crtendS.o` names are derived
from the selected public object labels. Strict consumer regressions verify
real downloaded ELF objects and reject source compilation in that path.

## Production and publication workflow

For a Darwin compiler-rt bundle, local staging looks like:

```sh
python3 prebuilt/runtimes/produce.py \
  --llvm-version 23.1.6 \
  --bundle @llvm//prebuilt/runtimes:compiler_rt_darwin \
  --bundle @llvm//prebuilt/runtimes:compiler_rt_darwin_execution \
  --output-dir /tmp/llvm-runtime-release
```

For Linux, stage compiler-rt, the selected C++ library, and both execution bundles:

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

These are staging commands, not evidence of a completed release. They use a
released minimal compiler with the exact selected indexed sources. Production
always forces `runtime_allow_download=false` to avoid repackaging downloaded
runtimes. Use a project workspace and its explicit platform to select a GCC
libstdc++ version or a custom runtime profile; `--llvm-version` creates a
temporary consumer and cannot resolve arbitrary project-owned labels.

The CLI stages archives, `catalog.json`, and `SHA256.txt`. Existing entries can
be merged with `--merge`; updates never prune unrelated versions or overwrite
immutable IDs/assets with different content. It does not upload or create a
GitHub release.

The proposed manual workflow tests two Darwin CPU families and a Linux matrix
of two CPU families, two C++ library families, and seven representative
sanitizer/build-policy combinations. Its optional publication step requires all
jobs, merges staged catalogs, verifies checksums, and creates a draft release
without overwriting assets or making it the latest release. The current matrix
must be reconsidered after provenance/compatibility separation; it is not a
commitment to permanent mode-by-mode duplication.

Publishing verified assets and updating the checked-in official index are
separate reviewed steps. Merely adding a new LLVM version to a compiler index
does not justify advertising runtime assets that have not been built and tested.

## Verification strategy and current evidence

Unit and analysis checks cover schema validation, exact source identity,
capability matching, profile differences, archive safety/determinism, checksum
verification, non-pruning merges, and immutable publication. Source-action
checks establish which instrumentation/optimization flags actually reach C++
library compilations.

Executable integration must build real source runtimes, stage them, download
them through a local HTTP server, select them under strict no-fallback policy,
and run consumers. Verify the absence of runtime compile actions on the prebuilt
path. Exercise static and shared libraries, matching headers, standard-library
operations, typed exceptions, and intentionally faulty sanitizer programs.
For shared libraries, prove the packaged library was loaded rather than letting
an installed system library rescue the test.

Test download-disabled builds, missing capabilities/profiles/targets, separate
execution configurations, exclusive catalogs, and checksum failures. A source
fallback must not turn a negative test into apparent prebuilt success.

### Current verification: dynamic musl, runtime revision 1

Native Linux aarch64, LLVM 23.1.6, Bazel 9.3.2, musl 1.2.6;
application mode `opt`, runtime policy `optimized`, GCC C++ version 17.0.0.
These are normal Bazel application builds, not replayed or manually edited link
commands. Every source case and downloaded case was built and executed
separately; downloaded cases disable source fallback.

| C++ library | Instrumentation | Source: static C++ | Source: shared C++ | Downloaded: static C++ | Downloaded: shared C++ |
| --- | --- | --- | --- | --- | --- |
| libc++ / libc++abi | None | Pass | Pass | Pass | Pass |
| libstdc++ 17.0.0 | None | Pass | Pass | Pass | Pass |
| libc++ / libc++abi | MSan | Pass | Pass | Pass | Pass |
| libstdc++ 17.0.0 | MSan | Pass | Pass | Pass | Pass |

All rows use dynamic libc. Clean consumers exercise thread-local storage,
threads, allocation, library-initialized stream input, containers and typed
exception catches. MSan additionally detects an uninitialized read inside a
worker thread, in **both C++ linkage modes and both runtime origins**: all eight
fault checks exit 86 and resolve `read_memory` to `fault.cc:4` using the internal
symbolizer, with external tools disabled and an empty `PATH`. That is 24
executed dynamic-musl programs, recorded in `musl-results.json`.
ELF interpreter/DSO checks verify the chosen loader, absence of glibc and
content identity of loaded C++ libraries. The downloaded graph contains no
compilation of the catalogued musl/C++/compiler-rt/symbolizer implementations;
the host glue and consumer PCM exceptions are described below.

Twelve additional source/downloaded checks pass with both C++ libraries:
fully static clean applications and bootstrap executables have no ELF
interpreter or shared dependencies, while dynamic bootstrap executables retain
the explicit deployment interpreter and run. Separately configured native
glibc/libc++ execution tools run under both runtime origins while the target
remains musl/MSan/libstdc++. These bring the total to **38 executed checks**,
recorded in `musl-results.json`, `musl-linkage-results.json` and
`musl-execution-results.json`. Static-libc MSan is also verified to fail with
the complete analysis diagnostic.

The local Docker run explicitly allows at most 128 process attempts, solely
for the exact pre-`main` MSan ASLR-layout fatal. Findings, crashes and all other
errors are never retried; container security and ASLR were not changed. Native
publication tests retain one attempt. This is not native x86_64, cross-target,
other-sanitizer or debug/custom-profile coverage. The official index remains
empty and no assets have been published.

### CI integration follow-up

The Darwin forced header is copied into its own generated, namespaced include
directory and resolved by name through `-isystem`, not an execroot-relative
`-include` path. Cargo relocates include directories before changing to a crate
directory, but does not relocate arbitrary forced-include filenames. This
fixes Cargo's missing-header failure without adding the repository source root
to the include search path or disabling the guard. Eleven portable compiler
regressions, including accepted and rejected compilation after changing
directory, pass on Bazel 8.5.0 and 9.3.2. The native macOS smoke command and
both versions' C/C++ search-order goldens pass, as do existing header-module
and module-map tests, buildifier and Gazelle's diff check.

Actual `rules_rs` Cargo builds pass on native Darwin arm64 and from Linux
aarch64 to both Darwin CPU targets, including both Rust link modes. The
cross-target executables are inspected, not executed on Linux. Musl analysis
tests now carry the existing `analysis` tag so Windows CI does not try to
execute their generated shell test runners. Runtime revision remains `1`.

### Earlier verification (local prototype snapshot 8)

The following earlier checks use source head `6e57236` and Bazel 9.3.2. They
identify retained prototype artifacts, not the final revision-1 runtime builds.
Runtime origin
and library linkage are independent: static C++ linkage does not imply static
libc, and building runtime sources does not prove a source-linked application
was executed. `Pass` in an application column below means actual execution.

#### Linux aarch64, LLVM 23.1.6, glibc 2.17

Application mode is `opt`; runtime policy is `optimized`. Target consumers use
an isolated actual glibc 2.17 interpreter/libc with eager binding. Source and
downloaded applications are built and executed separately. Each archive case
also stages and downloads bundles over local HTTP under strict no-fallback
policy, rejects runtime compilation on the prebuilt path and executes an
independently configured build tool.

| C++ library | Instrumentation | libc linkage | Source: static C++ | Source: shared C++ | Downloaded: static C++ | Downloaded: shared C++ |
| --- | --- | --- | --- | --- | --- | --- |
| libc++ / libc++abi | None | Dynamic | Pass | Pass | Pass | Pass |
| libstdc++ 17.0.0 | None | Dynamic | Pass | Pass | Pass | Pass |
| libc++ / libc++abi | MSan | Dynamic | Pass | Pass | Pass | Pass |
| libstdc++ 17.0.0 | MSan | Dynamic | Pass | Pass | Pass | Pass |

Clean consumers exercise streams, containers and typed exceptions. ELF
`INTERP`/`NEEDED` entries establish libc/C++ linkage; the shipped and loaded ELF
closure is audited for the glibc baseline, and loaded C++/unwind bytes must
match source outputs or target archives. The MSan fault program uses static
C++ linkage, with source and prebuilt runtimes checked separately. It must
report the deliberate uninitialized read and resolve `read_memory` to
`fault.cc:7` with external symbolizers disabled and an empty `PATH`.
Both C++ libraries pass that source/prebuilt fault check with exit status 86.
Shared-C++ fault reporting is not tested. Old userspace execution on the
current kernel is not old-kernel support.

#### Musl 1.2.6 through the normal application API

Native Linux aarch64, LLVM 23.1.6, `opt`, downloads disabled:

| C++ library | Instrumentation | libc linkage | Source: static C++ | Source: shared C++ | Downloaded runtimes |
| --- | --- | --- | --- | --- | --- |
| libc++ / libc++abi | None | Fully static | Pass; no interpreter/DSOs | Link fails: dynamic C++/ABI/unwind objects under `-static` | Not provided by built-in producer |
| libstdc++ 17.0.0 | None | Fully static | Pass; no interpreter/DSOs | Link fails: dynamic C++/unwind objects under `-static` | Not provided by built-in producer |
| libc++ / libc++abi | MSan | Fully static | Analysis rejection | Analysis rejection | Not provided |
| libstdc++ 17.0.0 | MSan | Fully static | Analysis rejection | Analysis rejection | Not provided |

These rows record the former static-only application policy, not the current
dynamic-musl API. The static-libc MSan rejection remains intentional. The
shared-C++ and dynamic-musl gaps were subsequently addressed and verified in
the revision-1 matrix above; the earlier manual-link feasibility probe is not
counted as normal application API support.
Other musl sanitizer combinations and fully static glibc consumers are not
established by this matrix.

#### Darwin arm64

Native LLVM 23.1.2 and 23.1.6 compiler-rt source/staging/download integrations
pass their original clean, ASan heap-overflow and UBSan/combined signed-overflow
checks, target/profile/capability mismatch handling and selected-checksum
failure tests. These packages contain compiler-rt only. `otool` confirms dynamic
libSystem and SDK shared libc++; no downloaded Darwin C++ library is tested.

A stronger separate C++ probe exercises streams, containers and a caught
`std::runtime_error`. Its results separate compiler-rt origin from SDK C++
linkage:

| LLVM | Instrumentation | libc linkage | C++ linkage | Source compiler-rt: clean / fault | Downloaded compiler-rt: clean / fault |
| --- | --- | --- | --- | --- | --- |
| 23.1.2 | ASan | Dynamic libSystem | SDK shared libc++ | Pass / pass | Pass / pass |
| 23.1.2 | UBSan | Dynamic libSystem | SDK shared libc++ | Pass / pass | Pass / pass |
| 23.1.2 | ASan + UBSan | Dynamic libSystem | SDK shared libc++ | Typed catch aborts / pass | Typed catch aborts / pass |
| 23.1.6 | ASan | Dynamic libSystem | SDK shared libc++ | Pass / pass | Pass / pass |
| 23.1.6 | UBSan | Dynamic libSystem | SDK shared libc++ | Pass / pass | Pass / pass |
| 23.1.6 | ASan + UBSan | Dynamic libSystem | SDK shared libc++ | Typed catch aborts / pass | Typed catch aborts / pass |

The fault is a heap overflow for ASan and signed overflow for UBSan/combined.
Both combined-sanitizer clean probes terminate with an uncaught
`std::runtime_error`, despite an explicit typed catch. This is a source-path
problem too, not an archive-only failure. Static Darwin C++, downloadable
Darwin C++ libraries and internal Darwin symbolization are not verified.
A passing smaller diagnostic fixture does not establish full C++ exception
support. Diagnosis identified the LLD unwind-metadata defect tracked in
[LLVM #224309](https://github.com/llvm/llvm-project/issues/224309): ASan plus
UBSan's `function` check gives `main` an unusable unwind entry. Relinking the
same object with Apple's linker passes; disabling only the function check
also passes under LLD. Those comparisons were verified on both LLVM versions.

The follow-up safety guard now rejects exceptions-enabled C++ under that
combination during compilation, before it can produce a deceptively successful
link. It checks actual compiler features, so target-local `no_exceptions` and
`-fno-sanitize=function` settings are honored. It applies equally to source
and downloaded runtimes, but not to runtime construction, ordinary C, other
target platforms, or either sanitizer alone. The rejection is conservative:
the build cannot prove that an exceptions-enabled application will never throw.

The explicit `--@llvm//config:darwin_linker=apple` setting retains exceptions
and all checks, using the installed `/usr/bin/ld`; it is an opt-in host-tool
dependency, not a newly hermetic linker. LLD remains the default, and runtime
construction retains its own linker policy. The other supported workarounds
disable exceptions or only the function-type check. See the
[configuration guide](../README.md#macos-sanitizers-and-c-exceptions).
The original table above records the pre-guard failure, not a failure of the
new Apple-linker configuration. Portable compiler probes test diagnostics and
effective option ordering, and the Darwin harness checks both runtime origins,
clean execution, deliberate ASan/UBSan faults and working exception catches.

Follow-up verification passes on native arm64 with LLVM 23.1.2 and 23.1.6:
both runtime origins reject the unsafe default with the complete diagnostic;
all three explicit workarounds run clean programs and retain real ASan and
UBSan findings; Apple-linker and function-check-disabled cases also execute
typed catches. A separate target-local `features = ["no_exceptions"]` consumer
runs for both origins. These are 16 passing source/downloaded cases, recorded
by the harness in `sanitizer-guard-results.json` for the two versions. The
complete round trips, checksum-failure tests and immutable local staging also
pass. Ten portable compiler regression tests pass on Bazel 8.5.0 and 9.3.2;
all existing header-module tests, module-map tests, buildifier and Gazelle's
diff check pass on Bazel 9.3.2. The guard is declared as a toolchain textual
header, so strict layering checks are preserved, not disabled.

The current-recipe LLVM 23.1.6 cross-build also passes: downloaded application
and runtime Mach-O architectures are x86_64, while the separately configured
arm64 build tool actually executes. The x86_64 target program is not executed;
this is not native x86_64 sanitizer coverage.

#### CI and evidence boundaries

All 46 normal PR CI jobs pass on `6e57236` in
[run 46249622770](https://github.com/hermeticbuild/hermetic-llvm/actions/runs/46249622770).
The nine catalog/tooling targets pass on Bazel 8.5.0 and 9.3.2. Local checks
also pass repository-wide buildifier, Gazelle's diff check, all 42 public
documentation extraction targets and eight Linux musl/MSan regressions.
The four Python test executables run without a system `python3` on `PATH`,
and Windows analysis confirms Linux-only regressions are incompatible there.
This is not the manually dispatched runtime publication matrix.

The broader optimization/debug/custom-profile evidence below is historical
and has not all been rerun on revision 8. The Linux harness separately runs
downloaded static/shared clean consumers and static-C++ fault programs; it
does not separately execute source-linked applications for those historical
cases. ASan leak detection is disabled, so these results are not LSan evidence.
TSan and the other unverified sanitizers are not catalog capabilities merely
because a library is present in an archive. Native x86_64 runtime round trips,
Windows runtime packaging and the full Linux cross matrix remain unverified.
The official index is empty and no public runtime assets have been uploaded.

### Historical verification (recipe revisions 5–7)

Initial local evidence for recipe revision `5` on its upstream base includes:

- Eight catalog/packaging/execution-helper test targets passing on both
  Bazel 9.3.2 and 8.5.0, including producer CLI forwarding of separate target
  and execution libc settings and project-owned recipes.
- Real macOS arm64 integration with LLVM 23.1.2 and 23.1.6, including ASan,
  UBSan, combined diagnostics, source/prebuilt selection, execution bundles,
  custom profiles, and publication staging.
- A positive LLVM 23.1.6 macOS arm64-execution/x86_64-target cross-build:
  selected prebuilt runtime and application Mach-O architectures verified as
  x86_64, and a separately configured arm64 build tool actually executed.
  The cross-target application was not executed.
- LLVM 23.1.6 Linux aarch64 consumers using both libc++ and GCC libstdc++:
  eight optimized cases (ordinary, ASan, MSan and UBSan), four debug cases
  (ordinary and MSan), and two ordinary fastbuild cases. These use glibc 2.28.
  Static/shared consumers, typed exceptions, deliberately faulty sanitizer
  programs, and packaged shared-library loading were exercised.
- ASan and MSan diagnostics with function names and source lines, with external
  symbolization disabled and an empty `PATH`. Full prebuilt consumer action
  graphs reject compiler-rt, C++ library, unwind and private symbolizer source
  compilation. Public CRT object labels select the packaged ELF objects.
- A complete custom Linux profile with libstdc++ and UBSan, including `-O1`,
  `-g`, CPU tuning and explicit language/link options: target and execution
  compiler-rt/C++ bundles were built, staged and selected, static/shared
  consumers ran, and an execution tool actually ran.
- Action analysis of 362 GCC C++ compile actions per configuration confirming
  ordinary builds have no sanitizer, ASan builds retain `-fsanitize=address`,
  and MSan builds retain `-fsanitize=memory` after the wrapper naming change.
- Seventy GCC source/configuration inventory audit tests passing during the
  prototype work. This does not establish the all-version compile/link matrix.

Optimized ASan+UBSan and debug MSan+UBSan libc++ cases also passed on revision
`5`, including rejection of glibc 2.28 archives for otherwise matching glibc
2.17 targets. The GNU debug MSan+UBSan case exposed the generated-path collision
described above.

Completed revision `6` reruns include:

- Eight unit test targets on both Bazel 9.3.2 and 8.5.0, and seventy GCC
  source/configuration inventory audits.
- Native macOS arm64 integration on LLVM 23.1.2 and 23.1.6, including sanitizer
  diagnostics, strict prebuilt selection, custom profiles and local staging.
- The LLVM 23.1.6 macOS arm64-execution/x86_64-target cross-build, with actual
  execution of the arm64 tool and architecture checks on the target artifacts.
  The x86_64 application was not executed.
- Four LLVM 23.1.6 Linux aarch64/glibc 2.28 cases: debug libstdc++ MSan with and
  without UBSan, and optimized libc++ ASan with and without UBSan. Both pairs
  staged byte-identical same-profile archives without allowing overwrites.
  Static/shared consumers, typed exceptions, sanitizer findings, internal
  symbolization without external tools, selected shared-library hashes,
  execution tools, raw CRT objects and glibc-baseline rejection were verified.

The broader fourteen-case Linux baseline and complete custom Linux profile
were not all rerun on revision `6`. Do not relabel that revision-5 evidence as a
complete revision-6 matrix.

#### Historical libc verification matrix

Historical scope: native Linux aarch64, LLVM 23.1.6, Bazel 9.3.2, optimized
source/runtime policy. GCC C++ results use GCC 17.0.0. Old-glibc execution uses an isolated
actual glibc 2.17 loader, not merely a newer host with version-compatible stubs.

| Target libc | C++ library | Ordinary consumer | MSan through normal application configuration |
| --- | --- | --- | --- |
| glibc 2.17 | libc++ | Source and downloaded consumers run. | Source and downloaded consumers run; faults detected and internally symbolized. |
| glibc 2.17 | libstdc++ 17.0.0 | Source consumers run. | Source and downloaded consumers run in static/shared C++ modes; faults detected and internally symbolized. |
| musl 1.2.6 | libc++ | Fully static source consumer runs. | Rejected during analysis: the application toolchain forces static libc. |
| musl 1.2.6 | libstdc++ 17.0.0 | Fully static source consumer runs. | Same early rejection. A diagnostic dynamic-libc experiment also passes; see below. |

These are specific verified combinations, not a claim for every architecture,
mode or sanitizer. Static C++ linkage is distinct from a fully static executable.
Both static/shared C++ consumers in the glibc rows use dynamically linked libc.

Detailed results:

- Ordinary glibc 2.17 libc++ compiler-rt/C++ archives were built, staged and
  selected under strict no-fallback policy. Static/shared consumers and a
  separately configured execution tool passed. An isolated CentOS
  `glibc-2.17-317.el7.aarch64` loader/libc then executed both target consumers
  with eager binding. All shipped ELF files and loaded dependencies were
  audited for glibc requirements; loaded C++ library hashes matched the archives.
  This establishes old-userspace execution on the current kernel, not
  old-kernel support or the whole sanitizer matrix.
- Ordinary glibc 2.17 GCC 17.0.0 libstdc++ source consumers also passed in both
  static/shared C++ linkage modes with the actual 2.17 loader and eager
  binding. Their loaded libraries matched the source runtime facade outputs,
  and the ELF closure's glibc requirements passed. This GNU case verifies
  source consumers, not a GNU prebuilt publication/selection round trip.
- The previously missing glibc 2.17/GCC 17.0.0 MSan case now passes with revision
  `7`: source-built static/shared C++ consumers run under the actual old loader,
  and a separate full source/staging/download/no-fallback integration passes.
  It checks the real execution tool, ELF CRT objects, absence of runtime-source
  compilation in the downloaded-consumer graph, profile/CPU/libc rejection,
  C++ library identity, typed exceptions and internal symbolization.
  Both downloaded consumers then ran directly under the old loader with eager
  binding. All 17 shipped/loaded ELF files passed the ABI audit, including
  content checks against the target archives for loaded C++/unwind libraries.
  The deliberate uninitialized read exited 86 and resolved `read_memory` to
  `fault.cc:7`, with an empty `PATH` and external symbolizers disabled.
- Glibc 2.17 libc++ MSan archives also passed the full source/staging/download
  integration, including the separately configured execution tool. Both clean
  consumers then ran directly with the actual 2.17 ELF interpreter and eager
  binding; the 19 shipped/loaded ELF files passed the ABI audit. The deliberate
  fault exited 86 with `MemorySanitizer: use-of-uninitialized-value`, resolving
  `read_memory` to `fault.cc:7` through the packaged internal symbolizer with
  external tools disabled and an empty `PATH`. Direct execution used adjacent
  copies patched to a short loader alias, not changes to the original outputs.
  Invoking the loader explicitly had produced the correct finding but wrong
  main-module attribution; the verifier now requires `--direct` for MSan fault
  checks. Three narrowly classified Docker ASLR startup retries were needed
  for the clean static-C++ consumer; actual findings never retried.
- Musl 1.2.6's ordinary libc++ source consumer built and ran standard-library
  operations and typed exception handling. Its ELF is fully static: no
  interpreter, shared dependencies or glibc version requirements. The
  `verify_libc.py musl-static` helper makes these checks repeatable.
- With revision `7`, the ordinary musl/GCC 17.0.0 libstdc++ source consumer
  also builds and runs. The static ELF audit confirms no interpreter, shared
  dependencies or glibc requirements. The original missing `stdio.h` failure
  needed the selected musl header dependency; the follow-on `fseeko64` failure
  exposed a probe-only `_LARGEFILE64_SOURCE` define absent from GCC's probe.
  Both new `e2e/rules_cc` executable regressions pass, exercising actual ABI
  demangling, streams and typed exceptions with libc++ and libstdc++.
  The libc++ test's data dependency also compiles the actual embedded
  symbolizer wrapper against musl through a test-only filegroup; the private
  implementation is not exposed as a public link dependency.
- The embedded symbolizer now guards its `pread64` wrapper with LLVM's own
  `SANITIZER_INTERCEPT_PREAD64` policy. The real musl/MSan source build passes
  compilation and native internal-symbolizer generation. It then fails linking
  the executable with `undefined hidden symbol: _DYNAMIC`: the current core
  forces fully static musl executables while MSan requires supported dynamic
  libc/linker integration. This is not a working musl MSan configuration, and
  the source compile fix is not advertised as one. The previously untested
  musl/GCC 17.0.0 MSan case also reaches this same link failure after successful
  C++ runtime and consumer compilation. Normal applications now reject the
  unsupported combination during analysis; runtime-building stages remain
  available for source/archive work.
- Revision `7` also preserves glibc 2.17/libc++ MSan source execution: the
  rebuilt clean consumer runs directly with the isolated old loader and the
  deliberate fault exits 86 with `read_memory` resolved to `fault.cc:7`.
  External symbolizers remain disabled, and the ELF/loaded-libc audit passes.
  The common source patch also applies without fuzz to LLVM 21.1.8 and 22.1.8.
- Built-in Linux archive generation rejects musl at its glibc constraint
  select. No musl assets or sanitizer capabilities have been added to a catalog.

### Musl MSan support and limitations

The normal application API now supports dynamic musl, independently of C++
`linkstatic`. Set `--@llvm//config:musl_linkage=dynamic` and deploy its matching
loader at `musl_dynamic_linker`, an absolute target-filesystem path. The default
is the CPU-specific `/lib/ld-musl-*.so.1`; no local build-cache path is embedded
automatically, and `$ORIGIN` is not valid in an ELF interpreter. Shared C++
libraries still need their runfiles or an equivalent deployed library layout.
Execution tools independently use their execution platform, `host_musl_linkage`
and `host_musl_dynamic_linker`. Application deployment paths do not enter runtime
archive compatibility or change the generated runtime libraries.

The built-in producers package pinned musl 1.2.6 libc/loader, headers and startup
objects, plus musl-specific compiler-rt and C++ bundles. Imported CRT objects
retain the canonical names expected by the compiler driver; the shared loader
retains executable archive permissions. Catalog capabilities cover ordinary
and MSan profiles, not unverified glibc sanitizer combinations copied to musl.
Runtime libraries are constructed against dynamic libc irrespective of the
consumer's linkage; bootstrap executables retain their configured linkage and
deployment interpreter. Thus the default fully static application remains
available without requiring an installed dynamic loader.

Static libc with MSan remains deliberately unsupported, including static PIE:
LLVM interceptors require a real dynamic loader and next-libc definitions.
The analysis diagnostic names the restriction and the dynamic-musl/glibc
alternatives before an expensive build. No fake `_DYNAMIC`, manual application
relink, disabled ASLR or suppressed sanitizer finding is used to bypass it.
Musl's shared library links required compiler builtins and applies upstream's
`--no-undefined`, `--exclude-libs=ALL` and `dynamic.list` policy. This both resolves
compiler helpers and prevents loader relocation from prematurely entering
MSan interceptors.

The repeatable `prebuilt/runtimes/musl_integration_test.py` checks source and
downloaded runtime consumers with libc++ and libstdc++, static/shared C++,
threads/TLS, allocation, typed exceptions and internally symbolized MSan faults
inside worker threads. It also checks fully static applications, static/dynamic
bootstrap executables and a separately configured glibc execution tool.
Downloads disable source fallback and prohibit compilation of the catalogued
runtime implementations. Small host wrappers, consumer header-module PCMs and
the independent glibc host's ABI stubs/nonshared support remain generated from
source; these are not bundled runtime payloads.

Native x86_64 round trips, the full cross-target/execution matrix, other musl
sanitizers, debug/custom profiles and configurable musl source releases remain
outside the locally verified combinations. The manual publication workflow
includes both Linux CPU families but has not been dispatched; no public assets
or official catalog entries have been added.

The glibc package used for this local execution check came from the official
CentOS vault. Its RPM SHA-256 is
`ca1976545bcd4a6c099f1b3e2505469083b6bb4901d2517275a8da4138c0b21a`.
The generic ELF verifier tests numeric ABI ordering, private/new-loader ABI
rejection, content-based imported-library identity and missing scan inputs.
The focused suite, including this verifier, has nine passing targets on both
Bazel 8.5.0 and 9.3.2.
After the musl fixes, both GCC inventory/audit suites also pass: 70 tests
across all 35 declared GCC versions. A mechanical check found no
probe-only `_LARGEFILE64_SOURCE` define in their upstream LFS checks.
The all-version, two-architecture C++26/compile-link sweep was started but
stopped for resource cost after 56,290 actions; it is not a completed green
compile/link matrix.

Verification found and corrected several issues: the optimized ASan fixture's
heap load could be optimized away; Linux UBSan needed the omitted
`clang_rt.ubsan_loop_detect.static` archive; generated-source debug paths and
diagnostic strings caused immutable archive collisions; the linker resource
directory bypassed
prebuilt CRT object selection. The heap access is now volatile, the required
UBSan library and CRT objects are packaged, generated paths are normalized, and
the linker resource directory uses the public runtime facades. Neither sanitizer
assertions nor checksum/immutability safeguards were relaxed.

This is not a full green publication matrix. Native x86_64 execution, the full
Linux cross-build matrix, all-version GCC link/compile smoke tests, and the
manual publication workflow have not all been demonstrated locally. No public
runtime assets exist yet. Do not infer unexecuted cases from the passing runs.

Docker MSan can fail before `main` when its address-layout repair attempts are
blocked by the container's personality/ASLR restrictions. The local integration
test has an explicit bounded startup-retry option for that exact diagnostic.
It defaults to one attempt and must not retry sanitizer findings or application
failures. Native publication CI does not enable the workaround; it is not a
reason to weaken sanitizer or container security settings.

Useful local commands are:

```sh
bazel test //runtimes/prebuilt:catalog_tests \
  //prebuilt/runtimes:package_test \
  //prebuilt/runtimes:produce_test \
  //prebuilt/runtimes:execute_test

python3 prebuilt/runtimes/integration_test.py \
  --llvm-version 23.1.2 --llvm-version 23.1.6

python3 prebuilt/runtimes/integration_test.py \
  --llvm-version 23.1.6 --cross-target

# Run on Linux. Filters are repeatable; add other matrix cases separately.
python3 prebuilt/runtimes/linux_integration_test.py \
  --llvm-version 23.1.6 --library libcxx --library libstdcxx \
  --variant msan --mode opt --runtime-optimization optimized
```

## Review and rollout sequence

1. Review the source-build sanitizer inheritance fix, upstream `cxxstdlib`
   wrapper usage, and regressions independently of catalog machinery. Review
   the symbolizer exception-personality fix as its own correctness change, and
   generated-source path normalization as a reproducibility prerequisite.
2. Reconcile exact profile matching with the agreed small-default policy.
   Separate provenance from compatibility and test effective equivalence across
   ordinary application modes. Define and verify debug-symbol delivery.
3. Review the catalog schema, project ownership/inheritance API, target/exec
   selection, stable providers, and portable archive contract with an empty
   official index.
4. Complete the native/cross-platform and all-version GCC matrix. Check source
   fallback behavior without relying on publication or prebuilt cache hits.
5. Before public artifact uploads, review license/notice payloads and source
   references as well as actual URLs, immutable identities, checksums, manifests
   and support claims. Exercise the verification workflow and obtain approval
   for publication before enabling official entries.
6. Expand platforms and feature combinations only with matching source support
   and executable regression coverage.

Draft review can happen on the development branch without enabling official
catalog entries or publishing runtime assets. The draft must keep its verified
results and outstanding acceptance gates explicit. Publishing runtime assets
requires separate review and approval; opening a draft does not authorize it.
