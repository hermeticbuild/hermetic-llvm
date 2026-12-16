"""Derive a linker order from indexed LLVM temporal traces."""

load(":transitions.bzl", "collect")

visibility("//rules")

def _llvm_profdata_order_impl(ctx):
    order = ctx.actions.declare_file(ctx.label.name + ".order")
    args = ctx.actions.args()
    args.add(ctx.executable._profdata)
    args.add(ctx.file.profile)
    args.add(order)
    args.add("_" if ctx.target_platform_has_constraint(ctx.attr._macos[platform_common.ConstraintValueInfo]) else "")
    ctx.actions.run(
        executable = ctx.executable._order,
        tools = [ctx.executable._profdata],
        arguments = [args],
        inputs = [ctx.file.profile],
        outputs = [order],
        execution_requirements = {"supports-path-mapping": "1"},
        mnemonic = "LlvmProfdataOrder",
        progress_message = "Ordering functions from %{input}",
        toolchain = None,
    )
    return [DefaultInfo(files = depset([order]))]

llvm_profdata_order = rule(
    implementation = _llvm_profdata_order_impl,
    doc = """Generate a .order file from temporal traces with llvm-profdata order.

The output can be used as the src of llvm_order_file. Symbols receive the
standard leading underscore for macOS targets.
""",
    # A generated profile may train the same binary that consumes this order.
    cfg = collect,
    attrs = {
        "profile": attr.label(
            mandatory = True,
            allow_single_file = [".profdata"],
            doc = "One indexed LLVM .profdata file containing temporal traces.",
        ),
        "_macos": attr.label(default = "@platforms//os:macos"),
        "_order": attr.label(
            default = ":profdata_order",
            cfg = "exec",
            executable = True,
        ),
        "_profdata": attr.label(
            default = "//tools:llvm-profdata",
            cfg = "exec",
            executable = True,
            allow_files = True,
        ),
    },
)
