"""Exposes the --save_temps outputs of C and C++ targets."""

def _save_temps_transition_impl(_settings, _attr):
    return {"//command_line_option:save_temps": True}

_save_temps_transition = transition(
    implementation = _save_temps_transition_impl,
    inputs = [],
    outputs = ["//command_line_option:save_temps"],
)

def _save_temps_files_impl(ctx):
    return [DefaultInfo(files = depset(transitive = [
        dep[OutputGroupInfo].temp_files_INTERNAL_
        for dep in ctx.attr.deps
    ]))]

save_temps_files = rule(
    implementation = _save_temps_files_impl,
    doc = "Builds deps with --save_temps and returns their preprocessed sources and assembly.",
    attrs = {
        "deps": attr.label_list(
            allow_empty = False,
            cfg = _save_temps_transition,
            providers = [OutputGroupInfo],
        ),
        "_allowlist_function_transition": attr.label(
            default = "@bazel_tools//tools/allowlists/function_transition_allowlist",
        ),
    },
)
