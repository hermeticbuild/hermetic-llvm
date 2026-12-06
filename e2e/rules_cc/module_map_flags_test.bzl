"""Checks which compile actions get the module map flags."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")
load("@bazel_tools//tools/cpp:toolchain_utils.bzl", "find_cpp_toolchain", "use_cpp_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")

_FLAG = "-fmodule-map-file-home-is-cwd"

def _module_map_flags_test_impl(ctx):
    env = analysistest.begin(ctx)
    cc_toolchain = find_cpp_toolchain(ctx)
    feature_configuration = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc_toolchain,
        requested_features = ["module_maps", "thin_lto"],
    )
    variables = cc_common.create_compile_variables(
        cc_toolchain = cc_toolchain,
        feature_configuration = feature_configuration,
    )

    for action_name, expected in [
        ("c++-compile", True),
        # A ThinLTO backend compiles bitcode, not source, so module map flags
        # do nothing there. They must stay off its command line so the shared
        # backend action is identical whether or not the rule that created it
        # had module_maps enabled.
        ("lto-backend", False),
    ]:
        command_line = cc_common.get_memory_inefficient_command_line(
            feature_configuration = feature_configuration,
            action_name = action_name,
            variables = variables,
        )
        found = _FLAG in command_line
        if found != expected:
            fail("%s: %s should %sbe on the %s command line, got: %s" % (
                ctx.label,
                _FLAG,
                "" if expected else "not ",
                action_name,
                command_line,
            ))
    return analysistest.end(env)

module_map_flags_test = rule(
    implementation = _module_map_flags_test_impl,
    analysis_test = True,
    fragments = ["cpp"],
    test = True,
    toolchains = use_cpp_toolchain(),
)
