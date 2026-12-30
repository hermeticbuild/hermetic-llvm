"""Checks that only the staged runtime toolchains opt compiles into path mapping."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@bazel_skylib//lib:unittest.bzl", "analysistest")
load("@bazel_tools//tools/cpp:toolchain_utils.bzl", "find_cpp_toolchain", "use_cpp_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")

_BOOTSTRAP_STAGE = "@llvm//toolchain:bootstrap_stage"
_FISSION = "//command_line_option:fission"
_PLATFORMS = "//command_line_option:platforms"
_RUNTIME_STAGE = "@llvm//toolchain:runtime_stage"

_MAPPED_ACTIONS = [
    "c-compile",
    "c++-compile",
    "assemble",
    "preprocess-assemble",
    "objc-compile",
    "objc++-compile",
    "clif-match",
]

_UNMAPPED_ACTIONS = [
    "c++-header-parsing",
    "c++-link-static-library",
    "c++-link-executable",
    "c++-link-dynamic-library",
    "lto-backend",
    "c++-module-compile",
    "c++-module-codegen",
    "linkstamp-compile",
]

_ToolchainRequirementsInfo = provider(
    doc = "Execution requirements of the cc toolchain, by action name.",
    fields = ["requirements", "windows_exec"],
)

def _toolchain_transition_impl(_settings, attr):
    return {
        _BOOTSTRAP_STAGE: "stage0_prebuilt_seed",
        _FISSION: attr.fission,
        _PLATFORMS: [attr.platform],
        _RUNTIME_STAGE: attr.stage,
    }

_toolchain_transition = transition(
    implementation = _toolchain_transition_impl,
    inputs = [],
    outputs = [_BOOTSTRAP_STAGE, _FISSION, _PLATFORMS, _RUNTIME_STAGE],
)

def _toolchain_requirements_impl(ctx):
    cc_toolchain = find_cpp_toolchain(ctx)
    feature_configuration = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc_toolchain,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features,
    )
    return [_ToolchainRequirementsInfo(
        requirements = {
            action: cc_common.get_execution_requirements(
                feature_configuration = feature_configuration,
                action_name = action,
            )
            for action in _MAPPED_ACTIONS + _UNMAPPED_ACTIONS
            if cc_common.action_is_enabled(
                feature_configuration = feature_configuration,
                action_name = action,
            )
        },
        windows_exec = cc_common.get_tool_for_action(
            feature_configuration = feature_configuration,
            action_name = "c-compile",
        ).endswith(".exe"),
    )]

_toolchain_requirements = rule(
    implementation = _toolchain_requirements_impl,
    attrs = {
        "fission": attr.string(default = "no"),
        "platform": attr.string(mandatory = True),
        "stage": attr.string(mandatory = True),
    },
    cfg = _toolchain_transition,
    fragments = ["cpp"],
    toolchains = use_cpp_toolchain(),
)

def _check_requirements(targets, staged):
    for target in targets:
        info = target[_ToolchainRequirementsInfo]
        mapped = staged and bazel_features.cc.supports_path_variable_patterns and not info.windows_exec
        for action, requirements in info.requirements.items():
            expected = mapped and action in _MAPPED_ACTIONS
            if ("supports-path-mapping" in requirements) != expected:
                fail("%s: %s should %sbe path mapped, got: %s" % (
                    target.label,
                    action,
                    "" if expected else "not ",
                    requirements,
                ))
        if "c-compile" not in info.requirements:
            fail("%s: c-compile is not enabled" % target.label)

def _runtime_path_mapping_test_impl(ctx):
    env = analysistest.begin(ctx)
    _check_requirements(ctx.attr.mapped, True)
    _check_requirements(ctx.attr.unmapped, False)
    return analysistest.end(env)

_runtime_path_mapping_test = rule(
    implementation = _runtime_path_mapping_test_impl,
    analysis_test = True,
    attrs = {
        "mapped": attr.label_list(providers = [_ToolchainRequirementsInfo]),
        "unmapped": attr.label_list(providers = [_ToolchainRequirementsInfo]),
    },
    test = True,
)

_LINUX = str(Label("@llvm//platforms:linux_x86_64"))
_UEFI = str(Label("@llvm//platforms:uefi_x86_64"))

def runtime_path_mapping_test(name, tags = []):
    """Checks which prebuilt toolchains path map their compiles.

    Args:
        name: Name of the test.
        tags: Tags of the test.
    """
    mapped = {
        "linux_" + stage: dict(platform = _LINUX, stage = stage)
        for stage in ["stage0", "stage1", "stage1_hosted"]
    }
    unmapped = {
        "linux_complete": dict(platform = _LINUX, stage = "complete"),
        "linux_stage0_fission": dict(fission = "yes", platform = _LINUX, stage = "stage0"),
        "linux_stage0_fission_dbg": dict(fission = "dbg", platform = _LINUX, stage = "stage0"),
        "uefi_stage0": dict(platform = _UEFI, stage = "stage0"),
    }
    for case, attrs in (mapped | unmapped).items():
        _toolchain_requirements(
            name = name + "_" + case,
            tags = ["manual"],
            **attrs
        )
    _runtime_path_mapping_test(
        name = name,
        mapped = [name + "_" + case for case in mapped],
        tags = tags,
        unmapped = [name + "_" + case for case in unmapped],
    )
