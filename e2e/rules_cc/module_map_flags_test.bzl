"""Checks that module map features stay out of ThinLTO backend compiles."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")
load("@bazel_tools//tools/cpp:toolchain_utils.bzl", "find_cpp_toolchain", "use_cpp_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")

# Flags that module_map_home_cwd and layering_check add to source compiles.
_SOURCE_COMPILE_FLAGS = [
    "-fmodule-map-file-home-is-cwd",
    "-fmodules-strict-decluse",
    "-Wprivate-header",
]

def _command_line(ctx, cc_toolchain, action_name, requested_features, unsupported_features):
    feature_configuration = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc_toolchain,
        requested_features = requested_features,
        unsupported_features = unsupported_features,
    )
    variables = cc_common.create_compile_variables(
        cc_toolchain = cc_toolchain,
        feature_configuration = feature_configuration,
    )
    return cc_common.get_memory_inefficient_command_line(
        feature_configuration = feature_configuration,
        action_name = action_name,
        variables = variables,
    )

def _module_map_flags_test_impl(ctx):
    env = analysistest.begin(ctx)
    cc_toolchain = find_cpp_toolchain(ctx)

    # A cc_library typically has module maps and layering checks on.
    with_module_maps = dict(
        requested_features = ["module_maps", "layering_check", "thin_lto"],
        unsupported_features = [],
    )

    # A rules_rust rust_library always has module maps (and so layering checks)
    # off.
    without_module_maps = dict(
        requested_features = ["thin_lto"],
        unsupported_features = ["module_maps"],
    )

    # Source compiles should still get the flags.
    compile_command_line = _command_line(ctx, cc_toolchain, "c++-compile", **with_module_maps)
    for flag in _SOURCE_COMPILE_FLAGS:
        if flag not in compile_command_line:
            fail("%s: %s should be on the c++-compile command line, got: %s" % (
                ctx.label,
                flag,
                compile_command_line,
            ))

    # Both rules can register a ThinLTO backend for the same bitcode object.
    # Bazel only dedupes the two if their command lines are identical, so
    # nothing that module_maps or layering_check enables may reach it.
    backend_with = _command_line(ctx, cc_toolchain, "lto-backend", **with_module_maps)
    backend_without = _command_line(ctx, cc_toolchain, "lto-backend", **without_module_maps)
    if backend_with != backend_without:
        fail("%s: the lto-backend command line depends on module_maps:\n  with:    %s\n  without: %s\n  only with:    %s\n  only without: %s" % (
            ctx.label,
            backend_with,
            backend_without,
            [arg for arg in backend_with if arg not in backend_without],
            [arg for arg in backend_without if arg not in backend_with],
        ))
    return analysistest.end(env)

module_map_flags_test = rule(
    implementation = _module_map_flags_test_impl,
    analysis_test = True,
    fragments = ["cpp"],
    test = True,
    toolchains = use_cpp_toolchain(),
)
