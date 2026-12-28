# Bring your own LLVM

To use a supported release, see [Selecting the LLVM version](../README.md#selecting-the-llvm-version).
For other revisions, choose a commit or a local checkout below.

## Build from a commit

In your project's `MODULE.bazel`, pin the LLVM commit and a compatible
hermetic-llvm revision. If you already use hermetic-llvm, update your
existing configuration.

```starlark
bazel_dep(name = "llvm")
git_override(
    module_name = "llvm",
    remote = "https://github.com/hermeticbuild/hermetic-llvm.git",
    commit = "cb83f47dd650fd9ffbc24d8c0fa4830161575aa2",
)

LLVM_COMMIT = "3cb136f98fe516e3162713bd952f6f2113af36bd"

llvm = use_extension("@llvm//extensions:llvm.bzl", "llvm")
llvm.version(llvm_version = "24.0.0")
llvm.from_archive(
    urls = ["https://github.com/llvm/llvm-project/archive/" + LLVM_COMMIT + ".tar.gz"],
    sha256 = "772938ebe39fe84d8a05099b5a8c40550da1d77718acf07695313a7591a1ba04",
    strip_prefix = "llvm-project-" + LLVM_COMMIT,
    default_patches = True,
)
use_repo(llvm, "llvm-project")

register_toolchains("@llvm//toolchain:all", "@llvm//toolchain/bootstrap:all")
```

Set `LLVM_COMMIT` to the full SHA of the [latest upstream commit](https://github.com/llvm/llvm-project/commits/main/)
or any revision you want to try. Set `llvm.version` from that commit's
`cmake/Modules/LLVMVersion.cmake` and `sha256` to the archive's digest.
For a fork, adjust the URL and `strip_prefix` to match its archive.

Use the resulting compiler for your target.

```sh
bazel build --@llvm//toolchain:bootstrap_stage=stage1_from_source //:app
```

## Use a local checkout

Replace `llvm.from_archive(...)` with the following, keeping `llvm.version`
in sync with your checkout.

```starlark
llvm.from_path(path = "../llvm-project")
```

The path is relative to your Bazel workspace. The checkout must contain
`utils/bazel/llvm-project-overlay`. `from_path` uses your checkout as is.
It skips hermetic-llvm's patches and runtime BUILD file replacements.
