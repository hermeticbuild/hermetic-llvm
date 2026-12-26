load("//platforms:common.bzl", "SUPPORTED_EXECS", "SUPPORTED_TARGETS")

_PLATFORMS_REPO = Label("@platforms//:incompatible").repo_name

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
declare_cc_toolchains(execs = _EXECS, _linkers = {linkers})
declare_toolchains(execs = _EXECS, targets = _TARGETS)
"""

_BOOTSTRAP_BUILD_TEMPLATE = """\
load("@llvm//toolchain/bootstrap:declare_toolchains.bzl", "declare_cc_toolchains", "declare_toolchains")

{platforms}
declare_cc_toolchains(execs = _EXECS)
declare_toolchains(execs = _EXECS, targets = _TARGETS)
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

def _constrain_platforms(platforms, constraints):
    # Each registration already supplies an OS and CPU. Intersect those axes
    # here so Bazel never sees two values of the same constraint setting.
    extra = []
    for constraint in constraints:
        if constraint.repo_name == _PLATFORMS_REPO and constraint.package == "os":
            system = "macos" if constraint.name == "osx" else constraint.name
            platforms = [(os, cpu) for os, cpu in platforms if os == system]
        elif constraint.repo_name == _PLATFORMS_REPO and constraint.package == "cpu":
            arch = "aarch64" if constraint.name == "arm64" else constraint.name
            platforms = [(os, cpu) for os, cpu in platforms if cpu == arch]
        else:
            extra.append(str(constraint))
    return platforms, extra

def _linker_config(tag, execs, targets):
    execs, exec_constraints = _constrain_platforms(execs, tag.exec_compatible_with)
    targets, target_constraints = _constrain_platforms(targets, tag.target_compatible_with)
    targets = [(os, cpu) for os, cpu in targets if os == "linux"]
    if not execs:
        fail("No registered execution platform matches the constraints for linker {}".format(tag.executable))
    if not targets:
        fail("No registered Linux target matches the constraints for linker {}".format(tag.executable))

    # Keep canonical labels when crossing into the generated repository.
    return dict(
        executable = str(tag.executable),
        execs = execs,
        exec_compatible_with = exec_constraints,
        targets = targets,
        target_compatible_with = target_constraints,
        target_settings = [str(setting) for setting in tag.target_settings],
    )

def _toolchain_impl(mctx):
    execs = []
    targets = []
    linkers = []

    for module in mctx.modules:
        if module.is_root:
            linkers = module.tags.linker
        for exec in module.tags.exec:
            platform = (exec.os, exec.arch)
            _validate_platform_pair("exec", platform, SUPPORTED_EXECS)
            execs.append(platform)
        for target in module.tags.target:
            platform = (target.os, target.arch)
            _validate_platform_pair("target", platform, SUPPORTED_TARGETS)
            targets.append(platform)

    if not execs:
        execs = SUPPORTED_EXECS

    if not targets:
        targets = SUPPORTED_TARGETS

    platforms = _PLATFORMS_TEMPLATE.format(
        execs = _format_platform_list(execs),
        targets = _format_platform_list(targets),
    )
    _toolchains_repository(
        name = "llvm_toolchains",
        build_file_content = _BUILD_TEMPLATE.format(
            platforms = platforms,
            linkers = repr([_linker_config(tag, execs, targets) for tag in linkers]),
        ),
        bootstrap_build_file_content = _BOOTSTRAP_BUILD_TEMPLATE.format(platforms = platforms),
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
            values = ["linux", "macos", "windows", "uefi", "none", "wasi"],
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

_linker_tag = tag_class(
    doc = "Use an external linker for matching Linux targets with prebuilt Clang. Only root module tags take effect.",
    attrs = {
        "executable": attr.label(mandatory = True, doc = "Self-contained linker executable for the execution platform."),
        "exec_compatible_with": attr.label_list(doc = "Constraints on the platform running the linker."),
        "target_compatible_with": attr.label_list(doc = "Constraints on the platform the linker produces binaries for."),
        "target_settings": attr.label_list(doc = "Configuration settings that must all match to select this linker."),
    },
)

toolchain = module_extension(
    implementation = _toolchain_impl,
    doc = "Generates LLVM toolchains for the requested target/exec platform pairs.",
    tag_classes = {
        "target": _target_platform_tag,
        "exec": _exec_platform_tag,
        "linker": _linker_tag,
    },
)
