load("//platforms:common.bzl", "COSMO_TARGET_CPUS", "SUPPORTED_EXECS", "SUPPORTED_TARGETS")

_PLATFORMS_TEMPLATE = """\
_EXECS = [
    {execs}
]

_TARGETS = [
    {targets}
]
"""

_BUILD_TEMPLATE = """\
load("@llvm//toolchain:declare_toolchains.bzl", "declare_cc_toolchains", "declare_toolchains")

{platforms}
declare_cc_toolchains(execs = _EXECS)
declare_toolchains(execs = _EXECS, targets = _TARGETS, cosmo_targets = {cosmo_targets})
"""

_BOOTSTRAP_BUILD_TEMPLATE = """\
load("@llvm//toolchain/bootstrap:declare_toolchains.bzl", "declare_cc_toolchains", "declare_toolchains")

{platforms}
declare_cc_toolchains(execs = _EXECS)
declare_toolchains(execs = _EXECS, targets = _TARGETS, cosmo_targets = {cosmo_targets})
"""

def _toolchains_repository_impl(rctx):
    rctx.file("BUILD.bazel", rctx.attr.build_file_content)
    rctx.file("bootstrap/BUILD.bazel", rctx.attr.bootstrap_build_file_content)
    return rctx.repo_metadata(reproducible = True)

_toolchains_repository = repository_rule(
    implementation = _toolchains_repository_impl,
    attrs = {
        "bootstrap_build_file_content": attr.string(mandatory = True),
        "build_file_content": attr.string(mandatory = True),
    },
)

def _format_platform_list(platforms):
    return ",\n    ".join([repr(platform) for platform in platforms])

def _validate_platform_pair(kind, platform, supported):
    if platform not in supported:
        fail("Unsupported {} platform {}".format(kind, platform))

def _toolchain_impl(mctx):
    execs = []
    targets = []
    cosmo_targets = []

    for module in mctx.modules:
        for exec in module.tags.exec:
            platform = (exec.os, exec.arch)
            _validate_platform_pair("exec", platform, SUPPORTED_EXECS)
            execs.append(platform)
        for target in module.tags.target:
            platform = (target.os, target.arch)
            if target.os == "cosmo":
                _validate_platform_pair("target", platform, [("cosmo", cpu) for cpu in COSMO_TARGET_CPUS])
                cosmo_targets.append(target.arch)
            else:
                _validate_platform_pair("target", platform, SUPPORTED_TARGETS)
                targets.append(platform)

    if not execs:
        execs = SUPPORTED_EXECS

    if not targets and not cosmo_targets:
        targets = SUPPORTED_TARGETS
        cosmo_targets = COSMO_TARGET_CPUS
    elif cosmo_targets:
        # The APE loader and Stage 1 compiler use the execution platform.
        native_targets = [(os, cpu) for os, cpu in execs if os != "windows"]
        targets = {platform: None for platform in targets + native_targets}.keys()

    platforms = _PLATFORMS_TEMPLATE.format(
        execs = _format_platform_list(execs),
        targets = _format_platform_list(targets),
    )
    _toolchains_repository(
        name = "llvm_toolchains",
        build_file_content = _BUILD_TEMPLATE.format(platforms = platforms, cosmo_targets = repr(cosmo_targets)),
        bootstrap_build_file_content = _BOOTSTRAP_BUILD_TEMPLATE.format(platforms = platforms, cosmo_targets = repr(cosmo_targets)),
    )

    # Report llvm_toolchains the way the root module uses the extension, so
    # a root module can make its usage a dev_dependency.
    dev = not mctx.root_module_has_non_dev_dependency
    return mctx.extension_metadata(
        reproducible = True,
        root_module_direct_deps = [] if dev else ["llvm_toolchains"],
        root_module_direct_dev_deps = ["llvm_toolchains"] if dev else [],
    )

_exec_platform_tag = tag_class(
    attrs = {
        "os": attr.string(
            mandatory = True,
            values = ["linux", "macos", "windows"],
        ),
        "arch": attr.string(
            mandatory = True,
            values = ["x86_64", "aarch64", "riscv64", "s390x", "armv7"],
        ),
    },
)

_target_platform_tag = tag_class(
    attrs = {
        "os": attr.string(
            mandatory = True,
            values = ["linux", "macos", "windows", "uefi", "none", "wasi", "cosmo"],
        ),
        "arch": attr.string(
            mandatory = True,
            values = [
                "x86_64",
                "aarch64",
                "riscv64",
                "s390x",
                "armv7",
                "bpfeb",
                "bpfel",
                "wasm32",
                "wasm64",
            ],
        ),
    },
)

toolchain = module_extension(
    implementation = _toolchain_impl,
    doc = "Generates LLVM toolchains for the requested target/exec platform pairs.",
    tag_classes = {
        "target": _target_platform_tag,
        "exec": _exec_platform_tag,
    },
)
