# Working at LLVM HEAD

[Verify LLVM HEAD](../.github/workflows/llvm-head.yml) builds the Stage 3
packages every Monday at 04:17 UTC. Use the [manual run instructions](../toolchain/bootstrap/README.md#verify-llvm-head)
to try another LLVM commit or download the archives. The workflow never
creates a release.

## Recover a build

Find the latest successful build on main. Add `--event schedule` to
restrict the search to weekly builds.

```sh
gh run list -R hermeticbuild/hermetic-llvm -w llvm-head.yml \
  --branch main --status success --limit 1 --json databaseId,attempt,headSha,url
```

Set `run` to the returned `databaseId` and `attempt` to the attempt number.
For a specific failure, use its run ID and attempt instead.
Check out `headSha` in a disposable hermetic-llvm checkout. The LLVM
commit is in the run summary and the artifact name. The build log also
records the numeric LLVM version and archive digest. A rerun of the same
workflow can resolve a different LLVM commit, so use the matching attempt.

```sh
gh run view "$run" -R hermeticbuild/hermetic-llvm --attempt "$attempt" --log |
  grep -E 'LLVM [0-9.]+ at [0-9a-f]{40}, SHA256'
```

## Build from an archive

This example built the Stage 1 driver for [macOS arm64](https://app.buildbuddy.io/invocation/96960a1d-c43e-47fb-b1ba-1575d3ae59de)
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

To replay a different run, change the version, commit and SHA-256 together.
For an untested commit, download its archive once, read the three version
components and add `--distdir="$distdir"` to the build to reuse the download.

```sh
rev=$(gh api repos/llvm/llvm-project/commits/main --jq .sha)
distdir=$(mktemp -d)
curl -fL "https://github.com/llvm/llvm-project/archive/$rev.tar.gz" -o "$distdir/$rev.tar.gz"
shasum -a 256 "$distdir/$rev.tar.gz"
tar -xOf "$distdir/$rev.tar.gz" "llvm-project-$rev/cmake/Modules/LLVMVersion.cmake"
```

Build the driver for the host where you will run it. Pick one command.
Omit `--config=remote` for local execution.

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

## Weekly investigation

Give an agent with access to GitHub Actions and Bazel this instruction
after the scheduled build, for example on Monday at 09:00 Europe/Paris.

> Follow [.agents/skills/llvm-head/SKILL.md](../.agents/skills/llvm-head/SKILL.md)
> for the latest scheduled Verify LLVM HEAD run. Report the result and
> keep proposed fixes local.

The agent reuses CI results and reproduces failures at the recorded commits.
