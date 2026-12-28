# Working at LLVM HEAD

Use a disposable checkout of hermetic-llvm main and record its commit with
`git rev-parse HEAD`. A Stage 1 build compiles LLVM from source using a
released Stage 0 compiler. For an unreleased LLVM version, a warning about
falling back to the default seed is expected.

## Choose an LLVM revision

For current HEAD, resolve the commit once. Download its archive, compute
the digest and read the major, minor and patch numbers from CMake.

```sh
rev=$(gh api repos/llvm/llvm-project/commits/main --jq .sha)
distdir=$(mktemp -d)
curl -fL "https://github.com/llvm/llvm-project/archive/$rev.tar.gz" -o "$distdir/$rev.tar.gz"
shasum -a 256 "$distdir/$rev.tar.gz"
tar -xOf "$distdir/$rev.tar.gz" "llvm-project-$rev/cmake/Modules/LLVMVersion.cmake"
```

Use those values for `LLVM_COMMIT`, `sha256` and `LLVM_VERSION` below.
Add `--distdir="$distdir"` to the build commands to reuse the download.

## Build from an archive

The following verified example built the Stage 1 driver for [macOS arm64](https://app.buildbuddy.io/invocation/96960a1d-c43e-47fb-b1ba-1575d3ae59de)
and [Linux x86_64](https://app.buildbuddy.io/invocation/b9b6e2f8-eb14-4c74-af75-2cdbab7c883b)
using [hermetic-llvm cb83f47d](https://github.com/hermeticbuild/hermetic-llvm/commit/cb83f47dd650fd9ffbc24d8c0fa4830161575aa2)
and [LLVM 24.0.0git at 3cb136f98fe5](https://github.com/llvm/llvm-project/commit/3cb136f98fe516e3162713bd952f6f2113af36bd).

In the root `MODULE.bazel`, replace the block from `LLVM_VERSION` through
`llvm.version(...)`. Keep `llvm.configure` and `use_repo`.

```starlark
LLVM_VERSION = "24.0.0"
LLVM_COMMIT = "3cb136f98fe516e3162713bd952f6f2113af36bd"

llvm = use_extension("//extensions:llvm.bzl", "llvm")
llvm.version(llvm_version = LLVM_VERSION)
llvm.from_archive(
    urls = ["https://github.com/llvm/llvm-project/archive/" + LLVM_COMMIT + ".tar.gz"],
    sha256 = "772938ebe39fe84d8a05099b5a8c40550da1d77718acf07695313a7591a1ba04",
    strip_prefix = "llvm-project-" + LLVM_COMMIT,
    default_patches = True,
)
```

Choose the target platform. Run or save each driver before switching
platforms because `bazel-bin` follows the most recent build. Omit
`--config=remote` for local execution.

```sh
bazel build --config=remote --platforms=//platforms:macos_aarch64 //toolchain/bootstrap/stage1:llvm
bazel build --config=remote --platforms=//platforms:linux_x86_64 //toolchain/bootstrap/stage1:llvm
```

## Work with local sources

For an LLVM checkout next to hermetic-llvm, keep the matching `llvm.version`
and replace the entire `llvm.from_archive(...)` call with the following.

```starlark
llvm.from_path(path = "../llvm-project")
```

The path is relative to the Bazel workspace root. `from_path` symlinks the
checkout and its `utils/bazel/llvm-project-overlay`. A plain upstream checkout
lacks the archive patches and runtime BUILD replacements. Check the mapping
with `bazel query --config=remote @llvm-project//:version`.

For an editable full driver, first build from the archive. Before changing
the module, copy the assembled source tree into a new sibling directory.
The overlay has already been applied. Create an empty overlay with an `llvm`
subdirectory so Bazel can write generated files outside the source copy.

```sh
src="$(bazel info output_base)/external/+llvm+llvm-project"
test ! -e ../llvm-dev && cp -R "$src/." ../llvm-dev &&
  mkdir -p ../llvm-dev/utils/bazel/llvm-project-overlay/llvm
```

Now use `llvm.from_path(path = "../llvm-dev")` and rebuild. Edit the copy
only. Confirm any fix against the original archive with the default patches.

## Check the driver

Use a driver built for the current host. Exercise bitcode linking and
profile merging, including the output filenames.

```sh
driver=bazel-bin/toolchain/bootstrap/stage1/llvm
"$driver" clang --version
tmp=$(mktemp -d)
printf 'int answer() { return 42; }\n' > "$tmp/answer.cc"
"$driver" clang -emit-llvm -c "$tmp/answer.cc" -o "$tmp/answer.bc"
"$driver" link -S "$tmp/answer.bc" -o="$tmp/answer.ll"
grep 'ret i32 42' "$tmp/answer.ll"
printf 'answer\n42\n1\n7\n' > "$tmp/profile.txt"
"$driver" profdata merge --num-threads=1 --output="$tmp/merged.profdata" "$tmp/profile.txt"
"$driver" profdata show --function=answer "$tmp/merged.profdata" | grep 'Function count: 7'
```

Check that a target-prefixed `lld-link` still calls the COFF linker. A
driver that selects the shorter `link` alias treats `/entry:answer` as a
bitcode filename. This example needs no Windows SDK.

```sh
printf 'int answer(void) { return 42; }\n' > "$tmp/answer.c"
"$driver" clang --target=x86_64-pc-windows-msvc -c "$tmp/answer.c" -o "$tmp/answer.obj"
"$driver" x86_64-pc-windows-msvc-lld-link /entry:answer /subsystem:console \
  /nodefaultlib "/out:$tmp/answer.exe" "$tmp/answer.obj"
"$driver" readobj -h "$tmp/answer.exe" | grep 'Format: COFF-x86-64'
```

## Check a downstream build

Use a second disposable checkout with its root module unchanged. In
`e2e/rules_cc/MODULE.bazel` replace the `llvm = use_extension(...)` line
with the archive block above, using `"@llvm//extensions:llvm.bzl"` as the
extension label. Keep the existing `use_repo`. Only one module can supply
a source override.

```sh
cd e2e/rules_cc
set -- --config=remote --extra_toolchains=@llvm_toolchains//bootstrap:all \
  --@llvm//toolchain:bootstrap_stage=stage1_from_source \
  --extra_execution_platforms=@llvm//:rbe_linux_x86_64 \
  --platforms=@llvm//platforms:linux_x86_64
bazel build "$@" //:main
bazel aquery "$@" 'mnemonic("CppCompile", //:main)'
```

Look for `bootstrap/stage1_linux_x86_64/bin/clang++` in the compile command
and `lib/clang/24` in the resource directory. Change only `--platforms` to
`@llvm//platforms:macos_aarch64` to cross-compile for macOS. Run the output
on its target platform. For local execution, omit the remote execution
platform flag and check the corresponding host compiler path.

## When HEAD breaks

Compare the failing files with the verified LLVM commit above. For missing
Bazel targets, inspect the assembled package and its upstream BUILD file in
`utils/bazel/llvm-project-overlay`. On a major version bump, check
`_LLVM_PATCHES_BY_MAJOR` in `extensions/llvm.bzl`. An unknown major silently
selects an empty patch list even with `default_patches = True`.

Retest a fix against the same archive with the default patches. Follow the
[patch policy](../3rd_party/llvm-project/README.d) for each affected release.
Without source overrides, check the default version in `MODULE.bazel` and the
other majors in `llvm_version_analysis` in `.github/workflows/ci.yaml`.
For libc++ changes, build the Linux runtimes since macOS can use SDK headers.
Refresh the verified example alongside a compatibility fix once it passes.
