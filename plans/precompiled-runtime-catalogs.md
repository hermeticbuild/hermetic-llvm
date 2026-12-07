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

### Delivery scope and verification hosts

The agreed scope for this prototype is:

- Split-DWARF runtime profiles remain source-only: use the existing source
  fallback, or fail explicitly when source fallback is disabled. Ordinary `-g`
  remains eligible for precompiled runtimes. Application fission alone does not
  exclude a runtime whose own effective compilation mode has fission disabled.
- Pursue a supported upstream imported-debug API separately. Completing that
  API and automatic DWO/DWP delivery is follow-up work, not an acceptance gate
  for this PR. Keep the existing fail-closed guards and their regressions.
- Run Linux x86_64 verification and heavyweight runtime compilation on Drogon.
  Run Darwin arm64 verification on the local Apple-silicon Mac. Run Linux
  aarch64 verification in an Apple Linux container on that Mac, reusing
  cross-built Drogon payloads where practical. Execution-only guest checks do
  not establish a complete native Bazel producer workflow.
- Defer Darwin Intel execution coverage. Cross-built x86_64 inspection is not
  relabeled as execution, and no Intel support claim may depend on that result.
  Intel execution is not a completion gate for this prototype; any later
  publication of Intel runtime capabilities needs matching verification.
- Control overlapping heavyweight workloads, not arbitrarily restrict every
  Bazel invocation to one job. A single pipeline may use sensible parallelism
  on the 18-core/64-GiB Mac. Avoid concurrent resource-intensive local pipelines,
  stop idle Bazel servers and temporary VMs, and retain useful archives/reports
  rather than unused processes. Docker and Colima remain stopped.

This complements the wider hermeticbuild work:

- [apple-sdk-gen](https://github.com/hermeticbuild/apple-sdk-gen) supplies
  generated Darwin arm64 SDK headers, module maps and linker stubs.
- [rules_kido](https://github.com/hermeticbuild/rules_kido) runs Darwin arm64
  command-line tools on Linux through Kido/QEMU, or natively on Apple silicon.

SDK inputs, portable runtime archives and explicit execution environments make
cross-platform builds easier to reproduce. These are complementary projects,
not new dependencies or integration requirements for this PR. Neither currently
provides Darwin Intel execution coverage or the missing Bazel debug-import API.

### Runtime selection and build settings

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

### Runtime-owned policy and producer provenance

The source runtime boundary now maps the explicit `optimized`/`debug` runtime
policy to Bazel's `opt`/`dbg` compilation mode and retains runtime library debug
information with `strip=never`. Profile evaluation and archive inputs use that
same configuration. Consequently the complete `build_profile` remains an exact
compatibility requirement, but ordinary application modes and stripping choices
no longer create distinct runtime profiles. Custom profile `select()` branches
on compilation mode follow the runtime policy, not the application's `-c`.
Explicit runtime flags, target/ABI constraints and instrumentation differences
are not removed from compatibility matching.

Native fission metadata is normalized to the runtime's effective mode. An
optimized runtime (`opt`) requested with `--fission=dbg` has the same profile as
one with fission disabled. If the runtime's mode is active, only that mode is
recorded; unrelated application modes do not create another compatibility key.
This changes metadata, not compiler flags, and does not enable the unsupported
split-DWARF delivery path. Ten actual-transition cases pass on Bazel 8.5.0,
9.3.2 and 10.0.0rc4, covering inactive, active, partial-mode and all-mode fission
settings under both runtime policies.

A real GNU ASan+UBSan producer check also passes: changing the application to
`dbg` with `--fission=dbg`, while retaining optimized runtimes, reproduces both
the original compiler-rt and C++ archive IDs, complete metadata and SHA-256
bytes. The archives are staged separately under `inactive-fission-cli`; the
original `notice-cli-producer` assets are preserved for direct comparison.

The producer's Bazel version is separately recorded in `build_provenance`, not
in the consumer compatibility key. Provenance changes still produce different
immutable asset IDs. A catalog cannot contain two overlapping compatible builds
just because they were produced by different Bazel versions. Native execution
recipes reuse a target archive only after comparing their complete metadata;
cross-builds and differing execution profiles keep their own archives.

Local Bazel 8.5.0 and 9.3.2 each pass 18 actual profile-transition cases spanning
three application modes, two runtime policies and three application strip
settings, including mode-dependent custom options. The native Darwin arm64
source-archive check also passes all six application-mode/runtime-policy cases:
both native roles reuse one archive, and its full checksum is identical across
application modes. Linux aarch64 also passes the three application modes with
optimized compiler-rt/libc++ archives, reusing two archives for both native
roles. A separate Linux GNU C++ run now passes all six application-mode/policy
cases: four target/execution archives per policy have identical full checksums
across application modes. Its target is aarch64/libstdc++ and its native
execution configuration is x86_64/libc++, so differing roles remain independent.
Real Darwin archives produced by Bazel 8.5.0 and 9.3.2 have identical profile
and compatibility hashes but distinct provenance and immutable asset IDs.
Complete symbol delivery is not established by these archive-sharing checks.

Basic native LLVM 23.1.6/glibc 2.28 round trips pass on both Linux arm64 and
x86_64: eight ordinary/ASan/MSan/UBSan cases per CPU across libc++ and GCC 17.0.0
libstdc++, downloaded static/shared clean consumers, static-C++ deliberate
faults and a separately configured native build tool. The x86_64 run uses one
MSan process attempt, with no Docker startup workaround. These initial result
files predate the added source-consumer/shared-fault checks below. A second
x86_64 run passes all eight cases with source-linked and downloaded static/shared
clean and deliberate-fault consumers, actual loaded-library identity checks,
and separately configured native build tools for both runtime origins.

The separate Linux x86_64 symbol probe passes for both optimized and debug
runtime policies, with static and shared runtime libraries in each policy.
All four executions report `symbol_runtime.cc:3` after a real archive
and HTTP round trip, with the entire producer workspace/output base hidden,
application debug information disabled, no external symbolizer and an empty
`PATH`. This demonstrates a runtime-owned source line, not just application
symbolization. This does not establish Darwin dSYM or split-debug delivery.

The LLVM 23.1.6 Darwin HTTP producer/consumer run passes with source and
downloaded runtimes, all four ASan+UBSan workarounds, clear rejection of the
unsafe configuration, checksum-failure propagation and local staging. A fresh
arm64-to-x86_64 cross-run builds the x86_64 programs and selects their runtime
archive while executing an arm64 build tool with its independent runtime.
It does not execute the x86_64 programs or establish native x86_64 coverage.

Explicit custom options record strings, not automatic content fingerprints for
files they reference. Project-owned recipes must declare and version those
inputs. Recording native split-debug or coverage settings also does not prove
that every auxiliary debug/coverage artifact is delivered; verify that payload
before publishing such profiles. Split-DWARF publication is explicitly rejected
until its delivery is implemented. Native FDO inputs remain source-only as
described below.

### Memory-bounded archive tooling

Archive creation now streams runtime files into the tar/gzip output instead of
holding the complete payload in memory. Checksum calculation and local staging
also read bounded chunks. Duplicate archive paths still require identical file
contents and permissions; existing assets remain immutable. A frozen checksum
from the original packager proves that streaming preserves archive bytes.
The Python regression packages a 16 MiB runtime payload with a peak Python
allocation budget below 6 MiB. This is a tooling-memory check, not a limit on
Bazel or compiler memory.

The symbol-delivery harness freezes completed baseline archives before starting
its producer. Bazel can remove or replace the original manifests while building
another configuration; a regression simulates that removal at the producer
boundary. The original integration attempt compiled its helper library but
stopped on this fixture race before running downloaded consumers. It is not
symbol-delivery evidence. The corrected optimized round trip passes as recorded
above for both optimized and debug policies.

### Standalone Darwin debug symbols

A Mach-O debug map referring to producer object files is not a standalone debug
payload. Darwin shared-library recipes now resolve that map with `dsymutil`
while the declared objects and archives are available. An aspect follows the
library's source/dependency/transitioning-export graph, including the actual
`compilation_outputs` objects. Missing-object warnings are fatal even if
`dsymutil` exits zero. Each archive records an adjacent `.dSYM` directory in its
artifact's `debug_symbols` field. Imports preserve the single-library
`DefaultInfo`, while exposing symbols through runfiles, declared link inputs
and the `runtime_debug_symbols` output group.

Both optimized and debug Mach-O helper round trips pass on an x86_64 Linux
execution host targeting Darwin arm64. Downloaded library/dSYM UUIDs match,
the consumer still exposes exactly one library, and `runtime.cc:3` resolves
with the complete producer workspace/output base hidden. Removing the dSYM
prevents that lookup. UUID/CPU validation reads bounded Mach-O load commands;
the minimal LLVM seed need not include `llvm-dwarfdump`. Byte-level parser,
missing-object and adjacent-packaging regressions also pass.

The harness's `--verify-compiler-rt` mode also passes for the actual ASan, UBSan,
LSan and TSan shared libraries under both policies: eight independently inspected
runtime/dSYM pairs. Each resolves runtime-owned compiler-rt lines with matching
UUIDs and the producer hidden; the missing-dSYM negative also passes. This is
complete-bundle symbol-delivery evidence, not native Darwin execution or proof
that every sanitizer is usable. Split-DWARF profiles remain source-only in this
PR; automatic precompiled delivery is a separate upstream/API follow-up.
No runtime build revision was added for these local prototype iterations.

Heavy verification runs should use bounded total worker counts and JVM heaps,
and be serialized on resource-constrained hosts. Linux verification can run on
a designated Linux host over SSH;
containers on macOS are not required. Keep workspaces, output bases and temporary
build files on a filesystem with adequate disk capacity, not a RAM-backed
`/tmp`. Preserve completed result files and disk caches without keeping idle
Bazel servers in memory. No GitHub workflow dispatch or publication is needed
for these checks.

### Split-DWARF delivery investigation

Split debug information needs its own delivery path, not merely a recorded
`--fission` value or a DWP containing recognizable strings. Native x86_64 Linux
probes with LLVM 23.1.6 establish these narrower facts:

| Mechanism | Verified result |
| --- | --- |
| Bazel 8.5.0 imported `CcInfo(debug_context = struct(...))` | Rejected: the constructor requires the native `DebugContext` type. The documented struct-shaped constructor is not portable across these Bazel versions. |
| Public `cc_binary.dwp` collection, without private debug fields | Passes on Bazel 8.5.0 and 9.3.2 after fixing native tool resolution: the DWP contains the underlying `cc_library`'s runtime-owned variable, and action audits verify the packaged `llvm-dwp` executable. This does not establish imported debug-context construction. |
| Public collector using the static runtime's own transition helper | A small stage-0 runtime fixture passes on both Bazel versions. Explicitly merging its collector DWP into a consumer DWP lets GDB read the archived runtime's local variable with the producer hidden. This proves matching collection for that fixture, not wiring every built-in recipe. |
| Public CcInfo-forwarding aspect through static/shared runtime wrappers | A small library using the actual stage-0 wrapper macros produces four nonempty DWPs across Bazel 8/9; each package's DWO IDs equal its real input units. The static consumer executes and GDB reads its local variable with the entire producer hidden on both versions; removing the package loses the variable. No private debug fields are read or debug-context objects constructed. Shared-package IDs are inspected, not a new shared-consumer execution. |
| Public collector and production import rule with real libunwind | Static and shared imports execute on both Bazel versions using normal toolchain registration. Each of the four DWPs contains exactly the three nonempty source-unit identities. With application debug information disabled and the producer hidden, GDB reads the runtime's `pc` parameter pointing to `main`; hiding the DWP loses that parameter. The shared checks also verify the loaded library's bytes against the configured runtime. |
| Bazel 9.3.2 static import carrying DWOs | The final consumer executes. GDB reads `runtime_catalog_local = 41` with the complete producer workspace/output base hidden; removing the consumer DWP loses the variable. |
| Bazel 9.3.2 static import carrying an already packaged DWP | The same producer-isolation and absent-sidecar checks pass. `llvm-dwp` can merge a runtime DWP into the final consumer DWP; individual DWOs need not become the public archive layout. |
| Bazel 9.3.2 shared import with an adjacent solib DWP | Declaring a sibling of the actual solib library works in the generated root package. The isolated consumer executes and GDB reads the runtime variable. Removing the copied sidecars loses it. |
| Shared library with a DWP only beside the downloaded original | Insufficient when the loader/debugger uses another solib symlink path. A sidecar must accompany that path too. |

The original Bazel 9 static/shared import consumers have application debug
information disabled. The later public-argument probe tests both debug-enabled
and `-g0` applications separately.
These are native debugger checks, not source-line or string-presence proxies.
LLVM 23.1.6's symbolizer `FRAME` query returns no locals for these split inputs,
including an explicitly supplied DWP, while its full-DWARF control reports
them. GDB reads the split payload correctly; an empty `FRAME` result alone is
therefore not evidence of a corrupt DWP.

The production feature remains guarded. The probes do not implement the
implicit compiler/C++ runtime path: its libraries use the toolchain's separate
runtime-solib directory, not just the direct import's solib. Static runtime
debug contexts must reach the final DWP without adding duplicate link libraries;
shared sidecars must reach the paths actually loaded. The checked library output
groups do not expose DWOs. The original Bazel 9 experiment reads an internal
debug-context field, which is not a supported producer collection contract.
Public binary DWP collection is a producer-side alternative. The first fixture uses
`configure_builder_for_runtimes(with_cfg(cc_binary), "stage0")` over the same
source dependencies as its static archive. GDB verifies that the collected DWP
matches the archived object's skeleton. The collector cannot simply depend on
the archive target: Bazel 8's static-runtime wrapper does not export `CcInfo`.
The isolated probe's new aspect follows source dependency/export edges through both runtime wrapper
macros and forwards existing CcInfos using public `cc_common.merge_cc_infos`.
The public binary collector can consume that forwarding target without reading
or constructing a private debug context. Four package/unit-identity checks and
two producer-hidden debugger positives/negatives pass; receipts are retained
under `evidence/public-wrapped-dwp-collection`. This establishes collection
through the wrapper macros, not archive integration for every built-in runtime.

A follow-up uses actual built-in libunwind recipes, normal registered toolchains
and the existing `runtime_import` rule, not the old injection-only fixture
toolchain. All four static/shared, Bazel 8/9 cases execute and pass isolated
debugger positives and missing-package negatives. Each 52,496-byte DWP has three
real compilation units from nine declared inputs; the other six are valid
empty target-specific or assembly DWO files. The CU-index identities match the
source units exactly. The installed readelf cannot decode DWARF-5 CU indexes,
so the audit reads their standardized signature table and separately requires
GDB to decode the runtime parameter. Executed binaries, configured shared
libraries, checksums, DWPs, action graphs and debugger logs are retained under
`evidence/builtin-libunwind-public-dwp`.
The shared missing-package controls use raw ELF-address breakpoints derived
from the actual function prologue. Both runs reach the same runtime instruction
before debug metadata is loaded; only parameter decoding is lost without the
DWP. This avoids counting GDB's failure to reset a named breakpoint as a
same-frame negative. These stronger controls pass on both Bazel versions and
retain their scripts, transcripts and JSON results alongside the original checks.

This follow-up deliberately deploys an adjacent library or consumer DWP. It
does not automate final-consumer merging or runtime-solib placement. Its
library-only package also omits unrelated source-built startup units, which
produce GDB warnings and prevent an unrestricted global-symbol lookup; that
failed lookup is retained separately. Reading libunwind's own local parameter
passes, but this is not complete consumer debug closure or a reason to enable
split-DWARF catalog publication.

Portable imported-context construction and shared runtime-solib delivery remain
unresolved. The documented
[compilation-output constructor](https://bazel.build/rules/lib/toplevel/cc_common#create_compilation_outputs)
only exposes object/PIC-object inputs; the pinned rules_cc implementation guards
its DWO-input parameters as private. The producer workaround therefore does not
solve importing an already compiled runtime's debug context.

#### Consumer API required to finish split-DWARF support

The upstream source audit on 2026-11-30 checked both the selected rules_cc
0.2.28 release and current main commit
[`9a290d2aa6c05f12c798918635f34f0f988abb8c`](https://github.com/bazelbuild/rules_cc/commit/9a290d2aa6c05f12c798918635f34f0f988abb8c).
A dependency-version update alone does not supply the missing interface:
[`create_compilation_outputs`](https://github.com/bazelbuild/rules_cc/blob/9a290d2aa6c05f12c798918635f34f0f988abb8c/cc/private/compile/cc_compilation_outputs.bzl#L144-L164)
still guards its DWO parameters, and
[`create_debug_context` and `merge_debug_context`](https://github.com/bazelbuild/rules_cc/blob/9a290d2aa6c05f12c798918635f34f0f988abb8c/cc/private/cc_info.bzl#L281-L305)
still check private-API access. Their presence on an implementation struct does
not make them supported public interfaces. The documented
[`DebugPackageInfo`](https://bazel.build/rules/lib/providers/DebugPackageInfo)
describes a binary's completed debug package; the checked
[`cc_binary` implementation](https://github.com/bazelbuild/rules_cc/blob/9a290d2aa6c05f12c798918635f34f0f988abb8c/cc/private/rules_impl/cc_binary_impl.bzl#L692-L704)
constructs its DWP from C++ debug contexts rather than importing dependency
packages through that provider.

Finishing this integration needs a supported consumer contract, not another
proof that LLVM can merge DWP files. The contract and its regression coverage
must address all of these points:

- Accept precompiled DWO/DWP inputs, distinguish PIC/non-PIC where necessary,
  and propagate debug-only inputs without adding duplicate link libraries.
- Create the final debug package when imported debug inputs exist even if the
  application's own compilation uses `-g0` and produces no DWOs.
- Include implicit compiler/C++ runtime and startup-object debug dependencies,
  not only explicit application `deps`; retain independent target/exec selection.
- Deliver shared sidecars beside both normal import solibs and the toolchain's
  distinct runtime-solib paths, with declared inputs/outputs and runfiles.
- Verify real downloaded static/shared consumers with the producer hidden,
  exact configured/loaded library identity, and missing-sidecar negatives on
  each supported Bazel version. Unrelated missing startup units must not be
  hidden or relabeled as complete consumer debug closure.

No allowlist bypass, fabricated compile action, dependency patch or upstream
issue/PR has been introduced for this gap. The agreed direction is to pursue a
supported upstream API separately while keeping split-DWARF runtime profiles
source-only in this PR. The existing source fallback and strict-prebuilt/
publication errors remain intentional and tested. This is deferred precompiled
runtime support, not completed delivery or an open acceptance gate for this PR.

An alternative consumer probe attempted to supply an extra runtime DWP through
public `cc_args` on the DWP action. It fails on both 8.5.0 and 9.3.2: action
audits show the runtime DWP is absent from the command line. With no application
DWOs, Bazel instead writes a zero-byte DWP without running the packager. The
isolated programs execute, but GDB cannot read the runtime variable in either
case; explicitly merged positive controls resolve it to `41` with the producer
hidden. The reports and retained consumers are recorded under
`evidence/public-dwp-injection-rejected` in the Drogon verification directory.
Toolchain argument injection is therefore not a demonstrated substitute for
debug-context integration. These are failed integration probes, not new
advertised support or failing ordinary runtime imports.

The guard also covers low-level Clang `-split-dwarf-file` and
`-split-dwarf-output` options, including `-Xclang` and comma-separated `-Wp,`
forwarding. Real Clang 23.1.6 compilations demonstrate that both forms emit an
external DWO without `-gsplit-dwarf`. Unit checks cover the spellings and
macro-definition false positives; three additional analysis tests cover
publication rejection, source fallback and the strict-prebuilt diagnostic with
native fission disabled. None of these guards completes split-DWARF delivery.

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

The producer and consumer must use the same requested runtime policy. Their
application compilation modes need not match: the runtime's effective mode is
determined by its own policy as described above.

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
| `build_provenance` | Producer Bazel version and effective runtime mode; not a consumer compatibility requirement. |
| `profile_sha256`, `compatibility_sha256`, `provenance_sha256` | Separate digests of the runtime profile, full compatibility metadata, and producer provenance. |
| `features` | Supported, required, unsupported, and incompatible feature declarations. |
| `artifacts` | Facade keys mapped to archive-relative paths and artifact kinds. |
| `notices` | Archive-relative license/notice files, also delivered through the imports' `runtime_notices` output group. |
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
licenses/...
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
The packager records separate profile, compatibility and producer-provenance
digests, appends an identity covering compatibility and provenance to the asset
ID, and calculates the finished archive's SHA-256. The
external catalog carries that archive checksum; an embedded manifest cannot
contain the checksum of the final archive containing itself.

Portable files and manifests make external consumption possible, but do not
remove ABI checks or provider/layout adaptation required by another toolchain.

### Redistribution notices

Built-in bundles include the available LLVM project/component license texts.
GNU C++ bundles additionally include the selected GCC release's five root
`COPYING*` texts; musl bundles include `COPYRIGHT`. Custom producers can supply
`notice_files` as files or filegroups. The packager rejects missing, duplicate
or unsafe notice paths and conflicting payloads. Imports retain exactly one
library in `DefaultInfo`; notices remain declared link inputs/runfiles and are
separately available through `runtime_notices`.

All 35 declared GCC notice filegroups, the LLVM filegroup and musl's filegroup
build successfully. A local-source override check preserves both a preexisting
notice-named source directory and a dangling symlink, leaves the symlink's
target absent, and copies notices to a distinct generated directory. Four
permanent Starlark tests cover fresh copies, existing directories, dangling
symlinks and minimal source fixtures on Bazel 8 and 9. Registering toolchains
without materializing the LLVM source repository still succeeds.

A real GNU ASan+UBSan source/prebuilt round trip passes after adding the texts.
The archive audit checks checksums and compares every original member: all
4,292 payload members across compiler-rt, target GNU ASan, and native-tool
libc++ archives retain their exact bytes and modes. Only notice members and
`runtime.json` change. Optimized/debug static/shared symbol probes also verify
the downloaded notice bytes against the archive and continue to resolve
runtime-owned source lines with the producer hidden. The Linux integration
harnesses for GNU Linux, musl and Darwin share the selected LLVM/GCC/musl notice
inventory check on each staged built-in bundle, with missing/duplicate/empty/
unlisted and manifest-mismatch regressions. This shared check does not imply
that all three native integration suites have been rerun after the change.

This is payload verification, not a claim that the final redistribution and
corresponding-source obligations have received legal review. That review,
including all embedded third-party components, remains a publication gate.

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
| `compiler_rt_linux` | Linux glibc and musl, aarch64 and x86_64 | ASan, MSan and UBSan on glibc; MSan on musl. |
| `cxxstdlib_linux` | Linux glibc and musl, aarch64 and x86_64 | libc++/libc++abi or version-selected libstdc++, with LLVM libunwind; ordinary/ASan/MSan variants on glibc, ordinary/MSan on musl. |
| `musl_linux` | Linux musl aarch64 and x86_64 | Libc, headers and startup objects for ordinary and MSan consumers. |

Declared producer coverage is not the same as completed verification or a
published support promise. Linux C++ capability metadata also permits UBSan
consumers; it does not assert that every C++ runtime implementation function is
itself UBSan-instrumented. LLVM libunwind retains its independent source policy.
Compiler-rt support libraries are not built by indiscriminately applying their
own application sanitizer to them.

TSan, LSan, CFI, and the other recognized runtime feature settings do not gain
prebuilt support merely because the schema knows their names. Verify, package,
and explicitly advertise each supported combination before enabling it. There
is no initial MSan claim for macOS/Windows or Windows runtime producer. Musl
capability coverage is limited to ordinary and MSan consumers, as recorded in
the separate native verification results below.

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
Compilation-mode branches in `select()` see the runtime policy's `opt` or `dbg`
configuration rather than the application's mode, including during source
fallback and metadata matching.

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

These source-build changes were exposed by verification. Review them separately
from catalog selection and packaging; they are correctness fixes, not
catalog-specific naming cleanup. GCC's runtime rules reuse the existing upstream
`cxxstdlib` wrappers rather than introducing sanitizer-specific target names.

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
An unsanitized LLVM 23.1.6 probe with two differently named generated-source
directories produced byte-identical binaries with the combined mapping. This
does not establish the same property for all sanitizer metadata.

A later native GNU ASan run exposed a separate path in `.rodata`: Clang 23.1.6
does not remap ASan's module filename with `-ffile-prefix-map`, and a source
`#line` directive does not change it either. LLVM has a
[proposed sanitizer prefix-map option](https://lists.llvm.org/pipermail/cfe-commits/Week-of-Mon-20260316/822300.html),
but this compiler rejects that option. Linux archive producers therefore also
use Bazel's `--experimental_output_paths=strip`: actual action input paths are
stable before Clang sees them. Linux minimal-compiler bindings mark runtime
compilation as path-mapping capable, not complete application compilation.
Globally forcing this execution requirement also maps LLVM's C++ module users
without updating their module maps; the real bundle build rejects that broader
setting with layering-check errors. This prototype does not claim to implement
general C++ module path mapping. A
generated, global-containing, ASan-instrumented source probe
produces identical static-library bytes with UBSan enabled and disabled even
though the outer Bazel configuration IDs differ. The integration harness
retains this check for both runtime policies; real bundle verification is a
separate gate, not implied by the small probe.
The Bazel 8.5.0 debug probe also verifies the negative control: unmapped builds
have different bytes and retain the distinct configuration IDs; runtime-only
mapping produces the same SHA-256 in both cases. The complete Bazel 9.3.2,
Linux x86_64 baseline/UBSan-combination matrix passes all 16 cases: libc++ and
libstdc++, ASan and MSan, optimized and debug runtime policies, with application
mode `opt`. Each case checks source/prebuilt static/shared behavior and
independent native tools. All 12 baseline archive identities/checksums are
identical in the combined run, including the GNU ASan configuration that first
exposed Clang's unmapped module filename. This proves reuse for the tested
matrix, not arbitrary compiler versions or platform combinations.

The mapping retains debug information and logical source filenames. It applies
independently of optimization policy so custom profiles enabling `-g` receive it
too, and changes neither ordinary application compilation nor the MSVC driver
route. The Linux regression checks actual assembly/C++ arguments, checks that
all generated GNU source/header roots are mapped, and rejects this runtime-only
mapping on application compile actions. Staging debug MSan with and without
UBSan must produce identical same-profile archives; that comparison is retained,
not bypassed by allowing overwrites.

The runtime build revision remains `1`, the first revision introduced by this
PR. Earlier local prototype assets and collision evidence are preserved in
separate verification directories; none was published or relabeled as a current
asset. Implementation iterations are not release-revision increments.

### Native Bazel 8 DWP tool resolution

The ordinary fission path exposed a separate existing toolchain defect: Bazel
8's native DWP action reads a legacy `dwp` tool path even when an action config
already selects `llvm-dwp`. The
[native adapter](https://github.com/bazelbuild/bazel/blob/8.5.0/src/main/starlark/builtins_bzl/common/cc/cc_toolchain_provider_helper.bzl)
requires normalized tool paths relative to the toolchain package and the full
legacy tool set once an action-capable tool has a legacy path. A `../` path to
another repository therefore does not fix it.

For Bazel 8 Linux targets only, toolchain registration selects a native
implementation declared beside the downloaded compiler's `bin/`. Existing hub
implementation labels remain unchanged; other target OSes retain their former
registration and layout. The paths select the compiler installation for the
execution platform, not an installed system tool or the target CPU. Bazel 9
retains its existing toolchain layout and action-based tool selection.

Public DWP collection passes on both versions with LLVM 23.1.6, and action
audits verify that the executable is the downloaded `bin/llvm-dwp`. The real
ordinary C++ fission regression passes on Bazel 8.5.0, including linking and
executing `Hello, World!`. The permanent test is enabled for Linux on both
Bazel versions; Bazel 8 requires the downloaded compiler seed, while the ASan
variant retains its existing Bazel 9 requirement. Source-bootstrapped Bazel 8
DWP tool paths remain outside this fix.
Toolchain-registration smoke builds pass on 8.5.0 and 9.3.2 without fetching
either LLVM sources or any minimal compiler archive. This prerequisite fix
does not enable precompiled-runtime split-DWARF publication or complete its
implicit runtime debug-provider/solib integration.

The Bazel 8.5.0 x86_64-to-aarch64 probe also passes: the built shared library is
an aarch64 ELF, its public DWP contains the runtime-owned variable, and the DWP
action executes the x86_64 minimal compiler's `llvm-dwp`. This is cross-build
inspection, not execution of the aarch64 library or a full runtime import test.

Both GNU dynamic-C++ test variants also pass on Bazel 8.5.0 and 9.3.2. They
compare the loaded `libstdc++.so.6` bytes with the configured runtime, rather
than assuming a source-build directory layout. Deliberately supplying a wrong
expected file fails with the intended different-runtime diagnostic on both
versions. The permanent check accepts source-built or downloaded runtimes;
these two-version end-to-end runs use the source backend.

### Upstream HEAD integration

The draft is based on upstream `0c60b89077114cc92cc9385d823b9fce1a75b042`.
Older runtime execution records below include an earlier
`9a8861b98d7dd1e9aa96b442af6eef6995270aa3` base. Their coverage is recorded
separately; rebasing does not establish a new full integration matrix. The
current acceptance table distinguishes subsequent checks on the current base.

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
| [#1010: shared symbolizer build](https://github.com/hermeticbuild/hermetic-llvm/pull/1010) | Integrated in the draft rebase. Preserve its fixed runtime linkmode alongside the prototype's personality isolation. |
| [#1012: MinGW COFF timestamps](https://github.com/hermeticbuild/hermetic-llvm/pull/1012), [#1013: MSVC ThinLTO timestamps](https://github.com/hermeticbuild/hermetic-llvm/pull/1013) | Inherited unchanged from the new base. These do not establish Windows prebuilt-runtime support. |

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
runtimes and `--experimental_output_paths=strip` for stable input paths in
path-mapping-capable runtime actions. Both policies take precedence over
conflicting CLI options; forwarding regressions check this for build and query.
Use a project workspace and its explicit platform to select a GCC
libstdc++ version or a custom runtime profile; `--llvm-version` creates a
temporary consumer and cannot resolve arbitrary project-owned labels.

The CLI stages archives, `catalog.json`, and `SHA256.txt`. Existing entries can
be merged with `--merge`; updates never prune unrelated versions or overwrite
immutable IDs/assets with different content. It does not upload or create a
GitHub release.

The prepared manual workflow tests two Darwin CPU families under both runtime
policies and a Linux matrix of two CPU families, two C++ library families, and
nine representative sanitizer/build-policy configurations. ASan/MSan jobs also
run their UBSan combinations. This covers all 12 instrumentation/policy pairs
per Linux CPU/library; the extra ordinary fastbuild case verifies sharing, not
a separate release policy. Eight musl jobs cover both CPUs, C++ families and
ordinary/MSan variants. The publication merge expects 48 verification catalogs
(four Darwin, 36 glibc and eight musl), separately from the result-report artifacts.

Baseline reports are copied before combined-sanitizer runs can overwrite them.
Separate verification artifacts retain completed result JSON even when a later
step fails; they are not inputs to the release merge. The optional publication
step requires all jobs, checks archive bytes with the bounded streaming checksum
helper, and creates a draft release without overwriting assets or making it
the latest release. Neither verification nor publication has been dispatched.

Publishing verified assets and updating the checked-in official index are
separate reviewed steps. Merely adding a new LLVM version to a compiler index
does not justify advertising runtime assets that have not been built and tested.

## Verification strategy and current evidence

### Resource budgets and cleanup

The Darwin, glibc, musl and mode-sharing integration harnesses run Bazel in
batch mode, so each invocation exits instead of retaining an idle JVM. They
default to two jobs and a 3 GiB JVM heap; `--jobs=1 --jvm-heap=1g` selects a
smaller budget. These limits bound concurrency and Java heap, not aggregate
child-process RSS. Generated fixtures ignore rc files; mode-sharing checks in
an existing configured workspace retain its rc files and explicit options.
HTTP archive servers close their sockets and join their worker threads in
`finally` blocks, including when verification fails. Regression tests exercise
the actual cleanup path and verify that selected limits reach build and
publication subprocesses.

Local Apple execution is allowed: the operational requirement is controlled
resource use, not avoiding the platform. Run memory-intensive matrices
sequentially, retain reports and reusable archives, and remove task-owned
disposable outputs once their evidence has been retained. Do not expunge a
caller's existing workspace or cache automatically. Docker/Colima remain off
for the current checks; prefer Drogon for heavyweight runtime builds. The
approved native Linux arm64 producer matrix uses one local Apple Linux guest
with 12 vCPUs, 24 GiB guest memory and a 4 GiB JVM heap. A guest-only Bazel
wrapper reuses one server for consecutive queries, uses a task-local disk
action cache, and shuts the server down when changing harness output bases.
The guest runs under `tini`, which reaps detached JVMs so shutdown does not
mistake a zombie process for a running server. Automatic guest removal reaps
the final server on success or failure. This avoids repeated JVM startup costs
without leaving an idle VM or server after verification.

### Coverage requirements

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

### Initial native arm64 verification: dynamic musl, runtime revision 1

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

This earlier local Docker run explicitly allowed at most 128 process attempts, solely
for the exact pre-`main` MSan ASLR-layout fatal. Findings, crashes and all other
errors are never retried; container security and ASLR were not changed. Native
publication tests retain one attempt. This is not native x86_64, cross-target,
other-sanitizer or debug/custom-profile coverage. The official index remains
empty and no assets have been published.

### Native x86_64 musl: retained execution evidence

The same four library/instrumentation cases pass natively on Drogon with LLVM
23.1.6, musl 1.2.6, GCC 17.0.0 and Bazel 9.3.2: 24 dynamic-musl consumers,
12 static/bootstrap consumers and two independently configured glibc/libc++
execution tools. This run uses two build jobs and no local Docker VM. Only the
exact MSan address-layout startup failure permits up to three local attempts;
sanitizer findings and other failures are not retried.

Each of the 38 executions retains its own executable copy, CPU and SHA-256,
before Bazel can replace an output during another configuration's build. The
audit verifies all 38 receipts, all eight staged archive checksums/notices and
11 target shared ELF libraries with no GLIBC symbol-version requirements.
Every dynamic consumer's loaded C++ library hash matches its staged archive.
Repeating the run reuses the same immutable archive IDs and checksums. Retained
program copies are CPU/checksum evidence, not self-contained deployment bundles.
The reports and audit are frozen under `evidence/native-musl-x86_64-complete`
in the task's Drogon verification directory. This establishes native x86_64
coverage for these cases, not every libc, sanitizer, policy or target combination.

### Native x86_64 glibc: ordinary and UBSan profiles

Eight additional LLVM 23.1.6/glibc 2.28 cases pass with application mode `opt`
and both runtime policies (`optimized` and `debug`): ordinary and UBSan consumers
using each C++ library (libstdc++ 17.0.0). Each case verifies source and strict downloaded static/shared
consumers, independently configured native build tools, loaded C++ bytes and the
wrong-glibc rejection. UBSan cases also execute their deliberately faulty
programs. All three unique archives per policy pass checksum and notice audits;
ordinary and UBSan configurations reuse the same applicable archive identities.
Reports and logs are frozen under `evidence/native-debug-default-ubsan` and
`evidence/native-optimized-default-ubsan`.

The combined audit verifies exactly 24 unique cases: two C++ libraries, six
instrumentation configurations (ordinary, ASan, MSan, UBSan, ASan+UBSan and
MSan+UBSan), and two runtime policies. Every case records successful source and
downloaded execution plus independent native build tools. The summary under
`evidence/native-sanitizer-matrix-complete` references the four frozen result
groups; the newer ordinary/UBSan runs extend, rather than relabel, the earlier
ASan/MSan and combined-UBSan evidence. This completes the scoped native glibc
matrix, not every platform, LLVM version or custom profile.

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

### Producer and verification corrections

Native verification exposed a default `py_binary` bootstrap dependency on a
system `python3`. Archive and dSYM actions now invoke the configured interpreter
directly with its declared runtime files. A real Linux-to-Darwin check then
exposed selection of the target's Darwin interpreter instead of executable
Linux Python. The producers now resolve Python and `dsymutil` in one explicit
execution group, independent of the archive's target platform. The public
`current_py_toolchain` forwarding target is transitioned to that execution
configuration; no private Python API or caller bootstrap flag is required.
Both optimized/debug Darwin producer/import round trips pass with this fix:
eight compiler-rt runtime/dSYM pairs have matching UUIDs and runtime-owned
source lines with the producer hidden; missing-sidecar negatives also pass.
These are cross-built symbol checks, not new Darwin execution claims.

Receipt copies are immutable and idempotent. Several consumers may use the
same read-only C++ library; retaining it again must not rewrite it or silently
replace already recorded bytes. Dedicated regressions cover both cases.

A cached probe result can leave its executable input unmaterialized. The
execution fixture now exposes an `execution_tool` output group, requested by
the glibc, musl and Darwin cross-target harnesses before inspecting the exact
configured tool. Both Linux harnesses also run that executable directly before
recording its CPU, checksum and result, rather than treating a cached probe
text file as a new execution. An analysis regression preserves the output-group
contract alongside the cross-target Python regression.

The normal PR CI exposed a Bazel 10.0.0rc4 compatibility issue: its Starlark
option converter returns `fission` as `no`, `yes` or comma-separated modes,
instead of the mode list returned by Bazel 8/9. The capture transition now
normalizes both representations to the same list before applying the runtime's
effective compilation mode. This preserves archive compatibility and prevents
both erroneous publication failures and missed source-only split-debug guards.
All 56 focused targets pass on Bazel 8.5.0, 9.3.2 and 10.0.0rc4, including new
partial-mode cases. The real compiler-rt producer on 10.0.0rc4 also rejects
`--fission=yes` with `CANNOT PUBLISH SPLIT-DWARF RUNTIMES` before compilation.
Direct configured-query comparisons of the complete optimized/debug fixture
profiles produce identical metadata on all three Bazel versions.
Before/after logs and the fixed source are retained under
`evidence/bazel10-fission` on Drogon. This fix does not change the Bazel 9.3.2
profile metadata used by the native execution matrix.

### Current native-platform verification

The local workflow and Darwin harness now cover both runtime policies. The
Darwin primary matrix checks ordinary/ASan/UBSan source and downloaded consumers,
verifies each executable's CPU and each loaded sanitizer dylib's bytes, and
retains per-case JSON. Combined-sanitizer workaround reports verify both ASan
and UBSan dylibs, not just ASan, and record CPU and policy. Native Bazel runs
clear ambient DYLD search/injection overrides and bound program execution;
the separate deployment checks below deliberately use a controlled search path.
Debug workspaces are separate, while the optimized workspace layout is unchanged.
Mocked unit tests verify the harness paths; native execution evidence is
recorded separately below.

| Platform | Recorded evidence | Remaining / scope boundary |
| --- | --- | --- |
| Linux x86_64 / glibc 2.28 target ABI | All 24 native library/instrumentation/policy cases pass, with source/downloaded consumers and independent tools. | Retain the scoped regression; this is not every glibc or LLVM version. |
| Linux aarch64 / glibc | All 24 native library/instrumentation/policy cases pass: 192 source/downloaded target executions and 48 fresh native build-tool executions. Both C++ families, static/shared linkage and optimized/debug runtime policies; glibc 2.28 target baseline on an actual glibc 2.41 guest. | This includes native runtime-source production, not just execution of cross-built payloads. Other LLVM/glibc combinations need independent evidence. |
| Linux / musl | Current native x86_64 and arm64 runs each pass 38 checks: 24 ordinary/MSan consumers, 12 static/bootstrap checks and two independent build tools. Both C++ families; exact executable bytes, CPU and checksums retained. | The scoped LLVM 23.1.6/musl 1.2.6 optimized-runtime matrix passes. Static-libc MSan remains explicitly rejected; other sanitizer/profile combinations need separate evidence. |
| Darwin arm64 | LLVM 23.1.6: 64 executions of cross-built source/prebuilt consumers, four unsafe-configuration rejections, eight Apple dSYM checks, and 20 fresh native Bazel/compiler executions using prebuilt runtimes, default library lookup and both linkers. | The scoped native prebuilt-consumer/default-lookup/linker checks pass. This run does not build runtime sources on the Mac. |
| Darwin x86_64 | Cross-built application/runtime CPU inspection and native arm64 execution tools. | Native Intel execution is deferred, not a gate for this prototype. Inspection is not native execution or a verified Intel sanitizer capability. |

Glibc versions in these tables identify the requested target ABI, not
necessarily the execution host's libc. A native run on a newer libc does not
replace the isolated old-loader compatibility checks recorded below.

Drogon provides native Linux x86_64; the local Mac provides Darwin arm64 and an
approved Linux arm64 guest route. The completed Mac consumer check used one
job and a 1-GiB JVM, but those historical settings are not a blanket limit on
future work. Bound overlapping heavyweight operations, choose suitable
parallelism within one pipeline, and stop temporary processes/VMs when done.
Runtime compilation stays on Drogon where practical; Docker/Colima stay stopped.
Verification evidence applies to its recorded source snapshot. CI results for
an earlier branch commit do not verify subsequent changes. Local Linux arm64
verification and deferred Intel coverage avoid requiring a CI dispatch to close
this prototype's host gap. Publishing runtime assets and enabling official
catalog entries remain separate approval-gated actions.

### Linux arm64: native source, archive and consumer matrix

The complete glibc matrix passes on source snapshot
`12183523660a0cfa487adcc9935ed199efc0c9eb`, LLVM 23.1.6 and Bazel 9.3.2.
Both libc++/libc++abi and GCC 17.0.0 libstdc++ are built under optimized and
debug runtime policies, with ordinary, ASan, MSan, UBSan, ASan+UBSan and
MSan+UBSan applications. Source and downloaded consumers use static/shared
C++ linkage, standard-library operations, typed exceptions and expected
sanitizer failures. Downloads disable source fallback; the action audit
rejects rebuilding catalogued runtime implementations, and a glibc 2.28
archive is explicitly rejected for a glibc 2.17 target.

| Phase | Configuration cases | Target-program executions | Fresh native tool executions | Catalog archives |
| --- | --- | --- | --- | --- |
| Ordinary / ASan / MSan / UBSan | 16 | 112 | 32 | 14 |
| ASan+UBSan / MSan+UBSan | 8 | 80 | 16 | 12 |

There are **14 unique archives**, not 26: combined-sanitizer verification
reuses the baseline archive identities with identical checksums. All 192
target executions and 48 independently configured build-tool executions
retain their exact ELF bytes, CPU, SHA-256 and execution result. Shared-C++
receipts also retain and check the actually loaded library. The reports,
catalogs and immutable archive merge are frozen and backed up under
`evidence/linux-arm64-native-20261130` in the Drogon task directory; each
phase's retained payload paths resolve within that phase's evidence folder.

This is native source/archive/import verification, unlike the initial
execution-only checks below. The pinned guest remains Linux aarch64 6.18.15
with glibc 2.41; the target ABI baseline remains 2.28. It has no
`/usr/bin/python3`: packaging uses the declared execution-platform Python.
One 12-vCPU/24-GiB Apple Linux guest runs the phases sequentially, with 12
Bazel jobs and a 4-GiB heap. No sanitizer startup retries are enabled.
The subsequent musl phase is recorded separately below. The guest was
automatically removed after all three phases passed, also terminating its Bazel
server. The Mac then reported 72 percent memory free. Reusable cache
files and the retained evidence remain on disk.

### Linux arm64: current native musl matrix

The same source snapshot, LLVM 23.1.6 and Bazel 9.3.2 pass the complete
musl 1.2.6 harness in the native arm64 guest. Application mode is `opt`, runtime
policy is `optimized`, and the GNU C++ version is 17.0.0. This is a native
source-build, archive-production and strict-download round trip, not just
execution of Drogon cross-builds.

| Checks | Native executions |
| --- | --- |
| Ordinary/MSan, libc++/libc++abi and libstdc++, source/downloaded, static/shared C++ linkage | 24 |
| Fully static clean applications/bootstrap tools and dynamic bootstrap tools, both C++ families and runtime origins | 12 |
| Independently configured glibc/libc++ execution tools, source/downloaded, while the target remains musl/MSan/libstdc++ | 2 |

All 38 checks pass. The 24 primary consumers include 16 clean executions and
eight deliberate MSan faults: the faults exit 86 and resolve `read_memory` to
`fault.cc:4` through the internal symbolizer, with external tools disabled.
Their loader traces and C++ library hashes verify the selected dynamic-musl
deployment. Strict downloaded-consumer action audits reject rebuilding the
catalogued runtime implementations. The linkage checks separately verify eight
fully static executables without ELF interpreters/DSOs and four dynamic
bootstrap executables with the explicit deployment interpreter. The two build
tools are materialized and freshly executed, not inferred from cached probe
text. A final negative analysis check rejects static-libc MSan with
`UNSUPPORTED MSAN CONFIGURATION` before compilation. No sanitizer startup
retries are enabled.

The three musl result files retain executable bytes, native ELF CPU checks and
SHA-256 receipts. Dynamic-consumer reports additionally retain loader traces
and loaded C++ library checksums; they do not claim separate retained copies of
every loaded library. All eight musl-phase catalog archives are retained.
Together with the glibc phases, the immutable merge contains 20 unique archives;
shared identities retain identical checksums. The complete evidence is frozen
under `evidence/linux-arm64-native-20261130` in the Drogon task directory and
independently audited there without trying to execute ARM binaries on x86_64.
This is not musl ASan/UBSan or debug-policy coverage, an old-glibc loader test,
or Darwin Intel execution evidence.

### Linux arm64: initial native prebuilt consumers of Drogon archives

The initial local Apple Linux guest checks provided native execution rather
than instruction emulation or an ELF-inspection proxy. Linux reports aarch64,
kernel 6.18.15 and glibc 2.41; the selected archives retain their glibc 2.28 target
baseline. Bazel 9.3.2 uses the current source snapshot, a project-owned catalog
served over guest-local HTTP, and disabled source fallback. The pinned guest
image is `python:3.13-slim` at OCI index digest
`sha256:7c61056e61ac89e852de05f3dc6fa51a6dd2181797bceed46aa725dd7cb2cd3b`.

Four optimized-runtime cases pass: MSan and MSan+UBSan, each with libc++ and
GCC 17.0.0 libstdc++. They execute 18 target programs: clean and deliberately
faulty static/shared consumers, plus the separate UBSan overflow programs for
the combined cases. MSan faults exit 86 and resolve `read_memory` and `fault.cc`
using the internal symbolizer; external symbolizers are disabled. Loaded shared
C++ library bytes match the configured runtime. Action audits reject source
compiler-rt/C++/unwind/private-symbolizer implementation compilation; the existing
glibc compatibility-stub/startup-object actions are not claimed as downloaded.

This was a native compiler/import/consumer check of cross-built runtimes, not a
native runtime-source producer run or an execution-tool transition check. Its
limited scope is superseded by the complete glibc matrix above; it does not
establish an updated musl result. Both temporary guests ran sequentially, with
four CPUs/eight GiB and four Bazel jobs within the one active local pipeline.
They were automatically
removed; batch-mode JVMs and HTTP workers exited. Host free-memory readings
stayed at 73--77 percent during the recorded checks. Reusable archives, output
files and reports remain on disk for the remaining verification, not in an idle VM.

Receipts, action logs, retained executable bytes and the verification recipe are
frozen under `evidence/linux-arm64-native-prebuilt-initial` in the Drogon task
directory. The original local work directory is
`/private/tmp/hermetic-linux-arm64.n6Knjf`.

### Darwin arm64: native execution without local builds

Linux x86_64 on Drogon compiled the LLVM 23.1.6 consumers and runtimes; this
Mac executed the resulting arm64 programs serially on macOS 26.6 (25G72).
No Mac Bazel, compiler, linker or VM build was started. The audited matrix has
exactly 24 unique origin/policy/variant/workaround groups and 64 executions:

| Checks, each with source/prebuilt and optimized/debug policies | Native executions |
| --- | --- |
| Ordinary, ASan and UBSan: clean/typed-exception programs and sanitizer-specific faults | 32 |
| ASan+UBSan: global no-exceptions, target-local no-exceptions and disabled function checks | 32 |

Four real compiler failures also verify the unsafe combined configuration's
diagnostic, one per origin/policy pair. Ordinary Darwin programs use SDK shared
libc++; this does not establish downloaded Darwin C++ library support. The
Apple-linker workaround is not part of this Linux-built matrix.

Every deployed executable and sanitizer dylib passes arm64 Mach-O, signature
and checksum checks. Dyld traces identify the exact copied runtime bytes;
combined cases require both ASan and UBSan dylibs. Clean programs and typed
catches succeed, and deliberately faulty programs produce their required
sanitizer diagnostics. Controlled `DYLD_LIBRARY_PATH` deployment is explicit:
these are real native runtime executions, not fresh native compiler builds or
proof of Bazel's default solib/runfile search paths. An early single-dylib
deployment failure is retained as rejected harness evidence; its repaired
fixtures have unchanged executable bytes and both required libraries.

All 12 strict-prebuilt configurations also pass real action-graph audits:
no compiler-rt, C++ library, unwinder or private LLVM implementation sources
compile. Two source-build positive controls each expose 616 such compile
actions, so this is not an empty-query check. Glibc ABI stubs/CRT, C++ module
maps and small host helper tools remain allowed support actions, not downloaded
runtime implementation payloads. Fourteen freshly executed Linux tools pass
ELF x86_64 and output checks across the prebuilt audits and source controls;
their evidence does not rely solely on cached generated probe files.

Apple's native `atos` also verifies all eight downloaded ASan/UBSan/LSan/TSan
runtime/dSYM pairs across both policies. UUIDs and checksums match; lookup agrees
with independently recorded LLVM source lines, and hiding each dSYM loses the
line. This verifies Apple-tool debug delivery, not LSan/TSan execution support.
The maintained Darwin symbol harness now performs those Apple checks on macOS.
Program children peak below 19 MiB and the symbolizer below 23 MiB in this run;
system memory remains about 84% free. Docker/Colima remain stopped.

Receipts are retained under `evidence/darwin-arm64-native-cross-built`; original
cross-build/deployment payloads remain in `darwin-target-execution-o2koxv5q`
and the symbol payloads in `darwin-native-symbols-65yuxvrp`. These local results
do not provide Linux arm64 or Darwin Intel execution evidence. Linux arm64 is
verified separately in its own subsection; Intel execution is explicitly deferred.

### Darwin arm64: bounded native Bazel/compiler checks

An additional fresh Bazel 9.3.2 workspace downloads the two existing Linux-built
Darwin archives over local HTTP and requires prebuilt runtimes with source
fallback disabled. Preflight action audits reject any compiler-rt, C++ library,
unwinder or private LLVM implementation compilation before a build can start.
One job, a 1 GiB JVM heap and explicit `cpu=1`/`memory=1024` local scheduling resources
apply to every query and build. These are process/scheduler controls, not a claim
that the JVM heap limit hard-caps every child process's RSS.

All six cases and 20 native executions pass: ASan with LLVM's linker and Apple's
linker, plus ASan+UBSan with Apple's linker, under both optimized and debug
runtime policies. Clean programs and typed catches succeed; the ASan and UBSan
faults produce their required diagnostics. Actual link-action flags verify the
selected linker. Each loaded sanitizer dylib matches the configured archive's
bytes, including both dylibs in combined cases. All DYLD search/injection
overrides are cleared: this verifies Bazel's default solib/runfile lookup,
unlike the explicitly controlled deployment check above.

Measured peak child RSS is 829,079,552 bytes (about 791 MiB); system memory
remains about 83% free. Every Bazel invocation uses batch mode, and the temporary
HTTP server stops in a `finally` block. Reports, recipes and fixture/source
checksums are retained under `evidence/darwin-arm64-native-bazel` before removing
the disposable native output base. Runtime archives remain available for
reproduction; no release or official catalog is changed. This is native Mac
consumer/compiler verification of cross-built runtimes, not a new native
source-runtime producer run or evidence for Linux arm64/Darwin Intel.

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
Windows runtime packaging and the full Linux cross matrix were unverified at
that snapshot. Subsequent native x86_64 and cross-build evidence is summarized
in the current acceptance table, rather than inferred from these older runs.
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
The original all-version, two-architecture C++26/compile-link sweep stopped for
resource cost after 56,290 actions. A bounded per-version replacement completed
27 version/CPU cases before local containers were stopped to relieve macOS
memory pressure: GCC 17.0.0 through 12.3.0 pass on both CPUs, and 12.2.0 passes
on aarch64. Native aarch64 static/shared programs execute and load the built GNU
library; x86_64 binaries are inspected cross-builds. This remains a partial
matrix, not a completed green all-version or native x86_64 result.

Verification found and corrected several issues: the optimized ASan fixture's
heap load could be optimized away; Linux UBSan needed the omitted
`clang_rt.ubsan_loop_detect.static` archive; generated-source debug paths and
diagnostic strings caused immutable archive collisions; the linker resource
directory bypassed
prebuilt CRT object selection. The heap access is now volatile, the required
UBSan library and CRT objects are packaged, generated paths are normalized, and
the linker resource directory uses the public runtime facades. Neither sanitizer
assertions nor checksum/immutability safeguards were relaxed.

This is not a full green publication matrix. The current acceptance table below
supersedes the earlier partial native and GCC sweep results: the scoped
all-version GCC matrix is complete, while wider cross-platform combinations and
the manual publication workflow are not. No public runtime assets exist yet.
Do not infer unexecuted cases from the passing runs.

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

# Builds real archives locally; proves sharing across application build modes.
python3 prebuilt/runtimes/mode_sharing_test.py

python3 prebuilt/runtimes/integration_test.py \
  --llvm-version 23.1.2 --llvm-version 23.1.6

python3 prebuilt/runtimes/integration_test.py \
  --llvm-version 23.1.6 --cross-target

# Run on Linux. Filters are repeatable; add other matrix cases separately.
python3 prebuilt/runtimes/linux_integration_test.py \
  --llvm-version 23.1.6 --library libcxx --library libstdcxx \
  --variant msan --mode opt --runtime-optimization optimized

# Can run on Linux; verifies Mach-O symbol delivery, not Darwin execution.
python3 prebuilt/runtimes/darwin_debug_test.py \
  --llvm-version 23.1.6 --target-cpu aarch64 --verify-compiler-rt
```

## Review and rollout sequence

Current acceptance evidence and the agreed scope boundaries are tracked
independently of earlier local snapshots:

| Acceptance area | Current evidence | Remaining / scope boundary |
| --- | --- | --- |
| Runtime policy versus provenance | Actual profile transitions on Bazel 8/9; byte-identical Darwin archives across application modes and both runtime policies; Linux libc++/compiler-rt sharing; all six GNU/Linux application-mode/policy cases with four independent cross-target/execution archives; producer provenance does not change compatibility. | The scoped policy/provenance checks pass. Retain their regressions when expanding profiles. |
| Target/execution selection | Darwin arm64-to-x86_64 applications and runtimes inspected, native execution tool run; 24 native glibc sanitizer/profile cases on each Linux CPU, with 192 target executions and 48 fresh tool executions on arm64; 38 native musl checks on each Linux CPU; x86_64-to-aarch64 MSan and custom-profile round trips pass with both C++ libraries, source/prebuilt static/shared linking and actual native execution tools. | The agreed Linux arm64 native coverage is complete. Broader cross-platform/capability combinations remain separate checks. Cross-target binaries are not native execution evidence. |
| All-version GCC | All 35 declared GCC versions, 17.0.0 through 8.1.0, pass on both CPUs: 70 unique version/CPU cases. All 35 x86_64 cases execute static/shared consumers and verify the loaded GNU library against the configured build output; aarch64 ELF files are inspected cross-builds. The action graph verifies use of the hermetic LLVM compiler. | This scoped matrix is complete. Cross-build inspection does not establish native aarch64 execution for every version. |
| Debug delivery and capability coverage | All four optimized/debug, static/shared Linux x86_64 symbol probes resolve a runtime-owned line with producer files hidden; native Apple lookup verifies eight runtime/dSYM pairs; 64 native arm64 executions cover the scoped cross-built Darwin matrix, and 20 fresh native Bazel/compiler executions verify prebuilt default lookup and both linkers. Four real-libunwind public-DWP/import checks pass on Bazel 8/9 with producer-hidden debugger positives and missing-package negatives. | Keep split-DWARF source-only with regression-tested guards; automatic precompiled split-debug delivery is a separate upstream/API follow-up, not this PR's gate. Darwin Intel execution is explicitly deferred. Symbol lookup and explicitly deployed DWPs are not full sanitizer or implicit-runtime delivery evidence. |
| Generated-source reproducibility | All 16 native x86_64 baseline/UBSan-combination cases pass for both C++ libraries, ASan/MSan and optimized/debug policies; all 12 baseline archives are reused with identical checksums. | Preserve this regression when changing runtime compilation/path mapping. Other platforms and compiler versions need independent evidence. |
| Notices and packaging | All 37 source notice groups build; real GNU ASan+UBSan round trip and four isolated notice/symbol probes pass. All 4,292 preexisting members in the three audited archives keep identical bytes/modes. | Review full redistribution/corresponding-source obligations before publication; the implemented payload checks are not that review. |

The Linux harness supports `--target-cpu` for a real cross-build while running
a separately configured native tool. That implementation is not a passing
Linux cross-build result until its recorded executions and ELF checks complete.
The bounded GCC runner records one CSV row per version/CPU, including the
actual C++26 translation-unit count and whether native execution occurred.
An incomplete CSV must never be reported as the full green matrix.

The extended Linux harness now separately exercises source-linked consumers and
shared-C++ fault programs as well as its original downloaded/static-fault checks.
Each runtime origin also executes its own native build tool. Earlier result files
without those fields are not evidence for the new checks. All eight extended
native x86_64 cases pass and record both runtime origins and execution-tool
checks. The separate x86_64-to-aarch64 MSan run also passes with both C++ libraries
and both generic/custom profiles: target ELF CPU checks and source/prebuilt
static/shared linking pass while x86_64 build tools actually execute. It does
not execute the aarch64 applications.

The native GCC sweep explicitly selects the project's LLVM toolchains rather
than depending on a producer's `.bazelrc`. It records and checks the compile
action graph: a system compiler must never count as hermetic LLVM coverage.
An initial native x86_64 attempt selected host GCC and was rejected as invalid
verification; its failures do not establish a runtime-source defect. The
corrected full sweep has finished and its CSV was audited against the declared
version list, not merely counted. Every version/CPU pair appears exactly once.

A separate Bazel 9 probe shows that imported runtime DWO or packaged DWP inputs
can reach a consumer's DWP: a freestanding native consumer executes, and GDB
reads the runtime-owned local variable with the entire producer hidden. Shared
imports also pass with sidecars adjacent to their solib paths. Removing the
delivered sidecars loses the debug variable. These are mechanism checks, not
natural implicit-runtime integration. Public DWP collection from an underlying
`cc_library` and through the actual static/shared runtime wrapper macros now
passes on both Bazel versions, using a small library and public CcInfo forwarding.
The same public collection mechanism and existing import rule also pass four
real-libunwind static/shared debugger checks with application debug information
disabled. These use explicitly deployed sidecars, not natural implicit-runtime
delivery. Wiring every built-in recipe, the distinct toolchain runtime-solib paths and
portable imported debug-context construction remain unresolved; the
archive schema does not yet advertise split-DWARF delivery. The pinned rules_cc
implementation marks its debug-context construction APIs private; these probes
do not turn that internal API into a supported production contract.
Publication and catalog validation explicitly reject active split-DWARF runtime
profiles rather than dropping their DWO/DWP files. Consumers use source fallback
or fail in strict-prebuilt mode. Mode-aware checks distinguish application
fission from fission active in the runtime's own compilation mode. Ordinary
`-g` remains supported. These guards prevent a broken support claim; they do not
complete split-debug integration, which is deferred from this PR rather than
advertised as supported.
The focused Bazel suite includes nine permanent publication/fallback analysis
regressions on 8.5.0, 9.3.2 and 10.0.0rc4. They exercise active versus inactive
runtime fission modes, low-level Clang split-debug options, source fallback and
the explicit strict-prebuilt error.
Separate real-source producer probes fail with the intended publication error
on all three Bazel versions. No public archive or official index entry was created.

After the notice changes, low-level split-debug guard fix, effective-fission
normalization and verification resource/cleanup controls, all 56 focused
Bazel targets pass on 8.5.0, 9.3.2 and 10.0.0rc4, including the four
source-override safety regressions, nine publication/fallback checks, a
cross-target producer interpreter regression, partial fission-mode cases and
the execution-tool output-group check. All 75 Python tooling tests pass. The
70 all-version GCC inventory/configuration audits, Gazelle diff check, full repository buildifier
check, all 44 public Starlark documentation targets and source-free toolchain
registration smoke build also pass. These checks do not replace the native
runtime execution matrix or establish split-DWARF integration.

1. Review the source-build sanitizer inheritance fix, upstream `cxxstdlib`
   wrapper usage, and regressions independently of catalog machinery. Review
   the symbolizer exception-personality fix as its own correctness change, and
   generated-source path normalization as a reproducibility prerequisite.
2. Retain the verified runtime-policy sharing, including Linux debug/GNU profiles.
   Keep producer provenance separate from compatibility and preserve genuine
   ABI/instrumentation distinctions. Preserve ordinary-debug delivery checks and
   the source-only split-DWARF guards; pursue automatic split-debug imports as a
   separate supported-upstream-API follow-up.
3. Review the catalog schema, project ownership/inheritance API, target/exec
   selection, stable providers, and portable archive contract with an empty
   official index.
4. Retain the completed 70-case GCC matrix and scoped native/cross-target runtime
   checks, including all 24 glibc cases and 38 musl checks in the native Linux
   arm64 guest. Darwin Intel execution is deferred, not a gate for
   this prototype. Expand later capability claims only with matching executable
   evidence. Check source fallback without relying on publication or prebuilt
   cache hits.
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
