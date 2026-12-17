"""Derive a linker order from indexed LLVM temporal traces."""

load(":transitions.bzl", "optimization_input")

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
    doc = """Derive a linker order file from the first calls recorded during training.

Supply a .profdata file with temporal traces, for example from
llvm_fdo_profile with instrumentation = "ir_temporal". Bazel runs
llvm-profdata order to produce one .order file and adds the standard
leading underscore to symbols for macOS targets.

Use the result as the src of llvm_order_file or select it with
--@llvm//config:order_file on a link that uses that setting.
""",
    # A generated profile may train the same binary that consumes this order.
    cfg = optimization_input,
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
