"""Writes the flags the C++ toolchain configures for the target's features."""

load("@rules_cc//cc:find_cc_toolchain.bzl", "find_cc_toolchain", "use_cc_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")

def _toolchain_flags_impl(ctx):
    cc_toolchain = find_cc_toolchain(ctx)
    feature_configuration = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc_toolchain,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features,
    )
    compile_variables = cc_common.create_compile_variables(
        cc_toolchain = cc_toolchain,
        feature_configuration = feature_configuration,
    )
    link_variables = cc_common.create_link_variables(
        cc_toolchain = cc_toolchain,
        feature_configuration = feature_configuration,
    )

    # One "<action>: <flag>" line per flag.
    lines = []
    for action_name, variables in [
        ("c-compile", compile_variables),
        ("c++-compile", compile_variables),
        ("c++-link-executable", link_variables),
        ("c++-link-dynamic-library", link_variables),
    ]:
        lines.extend([
            action_name + ": " + flag
            for flag in cc_common.get_memory_inefficient_command_line(
                feature_configuration = feature_configuration,
                action_name = action_name,
                variables = variables,
            )
        ])

    output = ctx.actions.declare_file(ctx.label.name + ".txt")
    ctx.actions.write(output, "\n".join(lines) + "\n")
    return [DefaultInfo(files = depset([output]))]

toolchain_flags = rule(
    implementation = _toolchain_flags_impl,
    fragments = ["cpp"],
    toolchains = use_cc_toolchain(),
)
