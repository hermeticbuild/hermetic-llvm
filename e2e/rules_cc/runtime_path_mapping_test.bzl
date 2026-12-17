"""Checks that only the staged runtime toolchains opt compiles into path mapping."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")
load("@bazel_tools//tools/cpp:toolchain_utils.bzl", "find_cpp_toolchain", "use_cpp_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")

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
    fields = ["stage", "requirements"],
)

def _stage_transition_impl(_settings, attr):
    return {_RUNTIME_STAGE: attr.stage}

_stage_transition = transition(
    implementation = _stage_transition_impl,
    inputs = [],
    outputs = [_RUNTIME_STAGE],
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
        stage = ctx.attr.stage,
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
    )]

toolchain_requirements = rule(
    implementation = _toolchain_requirements_impl,
    attrs = {"stage": attr.string(mandatory = True)},
    cfg = _stage_transition,
    fragments = ["cpp"],
    toolchains = use_cpp_toolchain(),
)

def _runtime_path_mapping_test_impl(ctx):
    env = analysistest.begin(ctx)
    for target in ctx.attr.stages:
        info = target[_ToolchainRequirementsInfo]
        staged = info.stage != "complete"
        for action in _MAPPED_ACTIONS:
            requirements = info.requirements.get(action, [])
            if ("supports-path-mapping" in requirements) != staged:
                fail("%s: with runtime_stage=%s, %s should %sbe path mapped, got: %s" % (
                    ctx.label,
                    info.stage,
                    action,
                    "" if staged else "not ",
                    requirements,
                ))
        for action in _UNMAPPED_ACTIONS:
            requirements = info.requirements.get(action, [])
            if "supports-path-mapping" in requirements:
                fail("%s: with runtime_stage=%s, %s should not be path mapped, got: %s" % (
                    ctx.label,
                    info.stage,
                    action,
                    requirements,
                ))
    return analysistest.end(env)

runtime_path_mapping_test = rule(
    implementation = _runtime_path_mapping_test_impl,
    analysis_test = True,
    attrs = {"stages": attr.label_list(providers = [_ToolchainRequirementsInfo])},
    test = True,
)
