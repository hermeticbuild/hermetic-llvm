"""Integration fixture: build and run a C++ tool in the execution configuration."""

load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")

shared_provider_probe = rule(
    implementation = lambda ctx: [ctx.attr.library[DefaultInfo]],
    attrs = {"library": attr.label(mandatory = True, providers = [CcSharedLibraryInfo])},
)

def _execution_probe_impl(ctx):
    output = ctx.actions.declare_file(ctx.label.name + ".txt")
    ctx.actions.run_shell(
        tools = [ctx.attr.tool[DefaultInfo].files_to_run],
        inputs = ctx.attr.tool[DefaultInfo].default_runfiles.files,
        outputs = [output],
        arguments = [ctx.executable.tool.path, output.path],
        command = '"$1" > "$2"',
    )
    return [
        DefaultInfo(files = depset([output])),
        # A cached probe output need not materialize its executable input.
        # Request this group to retain/execute the exact configured tool.
        OutputGroupInfo(execution_tool = depset([ctx.executable.tool])),
    ]

execution_probe = rule(
    implementation = _execution_probe_impl,
    attrs = {"tool": attr.label(mandatory = True, executable = True, cfg = "exec")},
)
