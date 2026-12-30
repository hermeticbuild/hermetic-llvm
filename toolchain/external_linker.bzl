"""Bind a linker to the execution platform of one prebuilt C++ toolchain."""

load("@rules_cc//cc/toolchains:args.bzl", "cc_args")
load("@rules_cc//cc/toolchains:feature_constraint.bzl", "cc_feature_constraint")

_use_builtin_linker = transition(
    implementation = lambda settings, attr: {"//toolchain:builtin_linker_only": True},
    inputs = [],
    outputs = ["//toolchain:builtin_linker_only"],
)

def _linker_impl(ctx):
    return [DefaultInfo(files = depset([ctx.executable.linker]))]

# Apply the guard before entering the exec configuration. It must survive
# further exec transitions, including build tools used by the linker itself.
_linker = rule(
    implementation = _linker_impl,
    cfg = _use_builtin_linker,
    attrs = {
        "linker": attr.label(
            mandatory = True,
            executable = True,
            allow_single_file = True,
            cfg = "exec",
        ),
        "_allowlist_function_transition": attr.label(default = "@bazel_tools//tools/allowlists/function_transition_allowlist"),
    },
)

def external_linker_args(name, executable, exec_compatible_with):
    tool = name + "_tool"
    _linker(
        name = tool,
        linker = executable,
        exec_compatible_with = exec_compatible_with,
    )

    # LLVM's indexing and ThinLTO backend protocol requires LLD.
    cc_feature_constraint(
        name = name + "_without_thin_lto",
        none_of = ["@rules_cc//cc/toolchains/args/thin_lto:feature"],
    )
    cc_args(
        name = name,
        actions = ["@rules_cc//cc/toolchains/actions:link_actions"],
        args = ["--ld-path={linker}"],
        data = [tool],
        format = {"linker": tool},
        requires_any_of = [name + "_without_thin_lto"],
    )
