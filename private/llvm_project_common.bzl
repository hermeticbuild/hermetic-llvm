load("//3rd_party/llvm-project/x.x/compiler-rt:lse_variants.bzl", "LSE_ATOMIC_VARIANTS")

LLVM_PROJECT_OVERLAY = "utils/bazel/llvm-project-overlay"

BOLT_RUNTIME_BUILD = Label("//3rd_party/llvm-project/x.x/bolt:runtime.BUILD.bazel")

_MAX_OVERLAY_DIRECTORIES = 1000000

def add_bolt_runtime(rctx):
    # A Git or local override may already supply its own runtime package.
    if not rctx.path("bolt/runtime/instr.cpp").exists:
        return
    if rctx.path("bolt/runtime/BUILD.bazel").exists or rctx.path("bolt/runtime/BUILD").exists:
        return
    rctx.file("bolt/runtime/BUILD.bazel", rctx.read(BOLT_RUNTIME_BUILD), executable = False)

def default_source_excludes():
    excludes = [
        "flang-rt",
        "polly",
        "orc-rt",
        "libclc",
        "offload",
        "libc/docs",
        "libc/utils/gn",
        "llvm/utils/mlgo-utils/*",
    ]

    test_docs_subprojects = [
        "bolt",
        "clang-tools-extra",
        "clang",
        "compiler-rt",
        "libcxx",
        "libcxxabi",
        "libunwind",
        "lld",
        "lldb",
        "llvm",
        "mlir",
        "flang",
    ]

    for subproject in test_docs_subprojects:
        if subproject != "mlir":
            excludes.append("{}/test/*".format(subproject))
        excludes.append("{}/docs/*".format(subproject))

    return excludes

def _extract_cmake_settings(rctx, path):
    settings = {
        "CMAKE_CXX_STANDARD": None,
        "LLVM_VERSION_MAJOR": None,
        "LLVM_VERSION_MINOR": None,
        "LLVM_VERSION_PATCH": None,
        "LLVM_VERSION_SUFFIX": None,
    }

    for line in rctx.read(path).splitlines():
        set_call = line.partition("(")
        if set_call[1] != "(" or set_call[0].strip().lower() != "set":
            continue

        key_value = set_call[2].strip()
        separator = key_value.find(" ")
        if separator < 0:
            continue
        key = key_value[:separator]

        if key == "LLVM_REQUIRED_CXX_STANDARD":
            key = "CMAKE_CXX_STANDARD"
            settings[key] = None
        if key not in settings or settings[key] != None:
            continue

        settings[key] = key_value[separator:].strip().partition(")")[0].partition(" ")[0]

    return settings

def llvm_version_settings(rctx):
    return _extract_cmake_settings(rctx, "cmake/Modules/LLVMVersion.cmake")

def _write_llvm_vars(rctx):
    settings = _extract_cmake_settings(rctx, "llvm/CMakeLists.txt")
    version_settings = llvm_version_settings(rctx)
    settings.update({key: value for key, value in version_settings.items() if value != None})
    settings["LLVM_VERSION_SUFFIX"] = settings["LLVM_VERSION_SUFFIX"] or ""
    settings["LLVM_VERSION"] = "{}.{}.{}".format(
        settings["LLVM_VERSION_MAJOR"],
        settings["LLVM_VERSION_MINOR"],
        settings["LLVM_VERSION_PATCH"],
    )
    settings["PACKAGE_VERSION"] = settings["LLVM_VERSION"] + settings["LLVM_VERSION_SUFFIX"]

    content = "# Generated from llvm/CMakeLists.txt\n\n"
    dictionary = "\nllvm_vars = {\n"
    for key, value in settings.items():
        content += '{} = "{}"\n'.format(key, value)
        dictionary += '    "{}": "{}",\n'.format(key, value)
    rctx.file("vars.bzl", content + dictionary + "}\n", executable = False)

def _write_llvm_targets(rctx):
    rctx.file(
        "llvm/targets.bzl",
        "llvm_targets = {}\n".format(rctx.attr.targets),
        executable = False,
    )

    bolt_targets = [target for target in rctx.attr.targets if target in ["AArch64", "X86", "RISCV"]]
    rctx.file(
        "bolt/targets.bzl",
        "bolt_targets = {}\n".format(bolt_targets),
        executable = False,
    )

def _expose_third_party_build_files(rctx):
    # Older LLVM releases provide a rules_foreign_cc pfm.BUILD in
    # utils/bazel/third_party_build. Keep it visible when present.
    if not rctx.path("utils/bazel/third_party_build/pfm.BUILD").exists:
        return

    bazelignore = rctx.read(".bazelignore")
    rctx.delete(".bazelignore")
    rctx.file(
        ".bazelignore",
        bazelignore.replace(
            "# Ignore the utils/bazel directory when this is overlayed onto the repo root.\nutils/bazel\n",
            "# Ignore {} after merging it into the repository root.\n{}\n".format(LLVM_PROJECT_OVERLAY, LLVM_PROJECT_OVERLAY),
        ),
        executable = False,
    )
    rctx.delete("utils/bazel/third_party_build/BUILD.bazel")
    rctx.file("utils/bazel/third_party_build/BUILD.bazel", """exports_files(["pfm.BUILD"])\n""", executable = False)

def _write_lse_atomic_sources(rctx):
    # One copy of lse.S per atomic helper, so the objects get distinct names
    # without a copy or symlink action each.
    lse = rctx.path("compiler-rt/lib/builtins/aarch64/lse.S")
    if not lse.exists:
        return
    content = rctx.read(lse, watch = "no")
    for pat, size, model in LSE_ATOMIC_VARIANTS:
        rctx.file(
            "compiler-rt/lib/builtins/aarch64/lse_{}_{}_{}.S".format(pat, size, model),
            content,
            executable = False,
            legacy_utf8 = False,
        )

def write_llvm_project_files(rctx):
    _expose_third_party_build_files(rctx)
    _write_lse_atomic_sources(rctx)
    rctx.file("BUILD.bazel", """\
load("@bazel_lib//:bzl_library.bzl", "bzl_library")

bzl_library(
    name = "version",
    srcs = ["vars.bzl"],
    visibility = ["//visibility:public"],
)
""", executable = False)
    _write_llvm_vars(rctx)
    _write_llvm_targets(rctx)

    helper = rctx.path("llvm/include/llvm/Transforms/IPO/InstrumentorRuntimeHelper.h")
    if helper.exists:
        # Read the source path so edits in a local LLVM checkout invalidate
        # the repository even when the overlay exposes the header via a symlink.
        rctx.file(
            "llvm/instrumentor.bzl",
            "INSTRUMENTOR_RUNTIME_HELPER = {}\n".format(repr(rctx.read(helper.realpath))),
            executable = False,
        )

def _relative_path(relative_dir, basename):
    if relative_dir == ".":
        return basename
    return relative_dir + "/" + basename

def copy_overlay(rctx, source_root):
    overlay_root = source_root.get_child(LLVM_PROJECT_OVERLAY)
    stack = ["."]
    for _ in range(_MAX_OVERLAY_DIRECTORIES):
        relative_dir = stack.pop()
        for entry in overlay_root.get_child(relative_dir).readdir():
            relative_path = _relative_path(relative_dir, entry.basename)
            if entry.is_dir:
                stack.append(relative_path)
            else:
                rctx.file(relative_path, rctx.read(entry), executable = False)
        if not stack:
            return
    fail("LLVM overlay contains more than {} directories".format(_MAX_OVERLAY_DIRECTORIES))

def symlink_source_and_overlay(rctx, source_root):
    overlay_root = source_root.get_child(LLVM_PROJECT_OVERLAY)
    target_root = rctx.path(".")
    stack = ["."]

    for _ in range(_MAX_OVERLAY_DIRECTORIES):
        relative_dir = stack.pop()
        overlay_dirs = {}

        for entry in overlay_root.get_child(relative_dir).readdir():
            relative_path = _relative_path(relative_dir, entry.basename)
            if entry.is_dir:
                stack.append(relative_path)
                overlay_dirs[entry.basename] = None
            else:
                rctx.symlink(entry, target_root.get_child(relative_path))

        for entry in source_root.get_child(relative_dir).readdir():
            if entry.basename not in overlay_dirs:
                relative_path = _relative_path(relative_dir, entry.basename)
                rctx.symlink(entry, target_root.get_child(relative_path))

        if not stack:
            return
    fail("LLVM overlay contains more than {} directories".format(_MAX_OVERLAY_DIRECTORIES))
