# Runtimes

## Source-build policy

Runtime libraries are built from source with their own controlled configuration.
`--@llvm//config:runtimes_optimization_mode=optimized` (the default) selects
optimized compilation with line-table debug information; `debug` selects full
debug information and the runtime's debug optimization policy. These choices
are independent of the application's `-c opt`, `-c dbg` or `-c fastbuild`.
On MSVC targets, compiler builtins and libc++ retain the application's Bazel
compilation mode so that every object selects the same debug or release CRT.
The runtime setting still controls optimization and debug information.
Runtime libraries are not stripped at this boundary, and arbitrary application
`--copt`, `--cxxopt` and `--linkopt` settings do not leak into their build.

Building a Darwin sanitizer dylib also produces its matching dSYM bundle.
Use the `dsyms` output group to select the bundle explicitly. Keep it beside
the dylib for source-line lookup after downloading cached artifacts.

Both LLVM libc++ and GCC libstdc++ preserve explicitly requested ASan/MSan
instrumentation through their source-library transitions. This does not make
every sanitizer/libc/platform combination supported. In particular:

- Fully static musl with MSan is rejected before compilation. Use dynamic musl
  libc, with either static or shared C++ linkage, or use a glibc target.
- Dynamic musl requires deployment of the matching source-built `libc.so`, which
  is also its loader. `musl_dynamic_linker` specifies an absolute deployment
  path, never a Bazel output path or `$ORIGIN` expression. Shared C++ libraries
  need their runfiles or an equivalent deployment layout as well.
- Runtime search paths use `$ORIGIN`, never Bazel's internal `$EXEC_ORIGIN`
  token. musl otherwise discards the entire RPATH, including valid entries.
- Execution tools select their own libc and use `host_musl_linkage` and
  `host_musl_dynamic_linker`, independently from target applications. Runtime
  libraries and CRT objects do not inherit an application's interpreter path;
  bootstrap executables retain their explicitly selected linkage and loader.
- The Darwin arm64 LLD guard rejects UBSan's function check with
  exception unwinding, including C bridges compiled with `-fexceptions`. The [README](../README.md#macos-sanitizers-and-c-exceptions)
  documents the explicit Apple-linker and reduced-coverage/no-exceptions
  alternatives. Apple's linker is installed externally, not made hermetic.

This source-build support does not add a runtime catalog, precompiled-runtime
imports/downloads, custom runtime caches or a runtime publication workflow.
Existing compiler distribution downloads and ordinary Bazel caching are
unaffected.

## Regression checks

From the repository root:

```sh
bazel test //tests/runtime_policy:tests //tests/darwin_sanitizers:guard_test
```

The runtime-policy suite checks both runtime modes under all three application
modes using real transitions. The portable guard test checks effective compiler
flags and forced includes from a changed working directory. On a native Mac,
`bazel test --extra_toolchains=//toolchain:all //tests/darwin_sanitizers/...`
additionally runs five sanitizer,
linker and typed-exception configurations. The native test verifies the
compiler's major version so a system toolchain cannot silently substitute for
the selected LLVM version. Add an explicit native `--platforms` and
`--extra_execution_platforms` when not already configured by the workspace.

From `e2e/rules_cc`, the ordinary static-musl consumers and configuration/loader
analysis tests are part of `bazel test //...`. For the native dynamic-musl
source-runtime matrix on Linux x86_64 or aarch64, run:

```sh
bash e2e/rules_cc/verify_musl_runtime.sh  # from the repository root
```

It builds both C++ libraries, static/shared C++ linkage, and ordinary/MSan
consumers; deploys only into a fresh temporary directory; checks the ELF
interpreter and loaded C++ library identity; and requires clean success or a
symbolized MSan fault as appropriate. It neither installs into `/lib` nor
retries sanitizer startup. `JOBS` and `JVM_HEAP` bound compilation resources;
each Bazel invocation uses batch mode, so no server is left running. Outputs
are retained at the printed temporary path for inspection; pass that path as
the script's first argument to reuse the ordinary Bazel outputs on a rerun.
These tests are
configuration-specific evidence, not a claim of every compiler/sanitizer/libc
combination.

# Start files (CRTstuff)

Location: %sysroot/usr/lib/\<triple\>/

In this order:

* crt1.o: startup sequence
  * crt1.o: `-no-pie`
  * Scrt1.o: `-pie`, `-shared`
  * rcrt1.o: `-static-pie`
  * gcrt1.o: for `-pg`
* crti.o: _init/_fini prolog as first object in .init section
* crtbegin.o (compiler-rt): .init_array,.fini_array entries for stuff like EH frame registration and cleanup
  * [NOT SUPPORTED HERE] In compat mode, these also walk the .ctors, .dtors arrays.
  * crtbegin.o: `-no-pie`
  * crtbeginS.o: `-pie`, `-shared`
  * crtbeginT.o: `-static-pie`
* crtend.o (compiler-rt): sentinel value for end of .eh_frame array.
  * [NOT SUPPORTED HERE] In compat mode, these also add sentinel end values for .ctors, .ctors arrays.
  * crtend.o: `-no-pie`
  * crtendS.o: `-pie`, `-shared`
  * crtendT.o: `-static-pie`
* crtn.o: _init/_fini epilog as last object in .init section

# Sanitizers

## Compatibility Matrix
Legend:
✓ = supported in practice
✗ = not compatible

|               | ASan | MSan | TSan | HWASan | UBSan | LSan |
|---------------|------|------|------|--------|-------|------|
| **ASan**      |  —   | ✗    | ✗    | ✗      | ✓     | ✓*   |
| **MSan**      | ✗    |  —   | ✗    | ✗      | ✓     | ✗    |
| **TSan**      | ✗    | ✗    |  —   | ✗      | ✓     | ✗    |
| **HWASan**    | ✗    | ✗    | ✗    |  —     | ✓     | ✗    |
| **UBSan**     | ✓    | ✓    | ✓    | ✓      |  —    | ✓    |
| **LSan**      | ✓*   | ✗    | ✗    | ✗      | ✓     |  —   |

*LSan is typically embedded inside ASan on most platforms (e.g. Linux).
It is not a meaningful independent pairing with the others.*

## References
- https://gist.github.com/cerisier/aadefc9d3d015799540308eb4c33db2e
- https://maskray.me/blog/2021-11-07-init-ctors-init-array
- https://gist.github.com/MaskRay/6c3910c7ab1df208c36cfedf965f6b51

# TODO
* TODO(cerisier): Write about everything else
