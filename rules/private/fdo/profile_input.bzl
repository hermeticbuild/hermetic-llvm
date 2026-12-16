"""Pass an external indexed profile through the same configuration as a merged one."""

load(":transitions.bzl", "collect")

visibility("private")

def _profile_input_impl(ctx):
    # Symbolic macros receive a select() even for an omitted workload list.
    if ctx.attr.workloads:
        fail("profile and workloads are mutually exclusive")
    return [DefaultInfo(files = depset([ctx.file.src]))]

profile_input = rule(
    implementation = _profile_input_impl,
    # A generated profile may itself need the C++ toolchain.
    cfg = collect,
    attrs = {
        "src": attr.label(mandatory = True, allow_single_file = [".profdata"]),
        "workloads": attr.label_list(),
    },
)
