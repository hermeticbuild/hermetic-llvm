"""Supply an order file to the selected product's link."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")

visibility("public")

# Bazel 8 has no target scope for label flags. Clear the selection before
# resolving src since a tool used to generate the order can itself depend on
# this rule. By the time the rule implementation runs the cycle already exists.
def _scope_order_file_impl(settings, _attr):
    if settings["//command_line_option:is exec configuration"]:
        return {"//config:order_file": Label("//config:no_order_file")}
    return {}

_scope_order_file = transition(
    implementation = _scope_order_file_impl,
    inputs = ["//command_line_option:is exec configuration"],
    outputs = ["//config:order_file"],
)

def _llvm_order_file_impl(ctx):
    if ctx.attr.src.label == Label("//config:no_order_file"):
        return [CcInfo()]

    # A directly supplied src can also reach the exec configuration.
    if bazel_features.rules.is_tool_configuration_public and ctx.configuration.is_tool_configuration():
        return [CcInfo()]
    if len(ctx.files.src) != 1:
        fail("src must produce exactly one order file", attr = "src")
    order = ctx.files.src[0]

    # -Wl, splits paths containing commas into multiple linker arguments.
    if ctx.target_platform_has_constraint(ctx.attr._linux[platform_common.ConstraintValueInfo]):
        flags = ["-Xlinker", "--symbol-ordering-file=" + order.path]
    elif ctx.target_platform_has_constraint(ctx.attr._macos[platform_common.ConstraintValueInfo]):
        flags = ["-Xlinker", "-order_file", "-Xlinker", order.path]
    else:
        fail("llvm_order_file supports Linux and macOS targets")

    # cc_shared_library's _filter_inputs drops flags-only linker inputs.
    # An empty ar archive (just the magic header) keeps the input on the
    # selected link without compiling or contributing any code.
    archive = ctx.actions.declare_file(ctx.label.name + ".a")
    ctx.actions.write(archive, "!<arch>\n")
    library = cc_common.create_library_to_link(
        actions = ctx.actions,
        static_library = archive,
    )
    linker_input = cc_common.create_linker_input(
        owner = ctx.label,
        libraries = depset([library]),
        user_link_flags = flags,
        additional_inputs = depset([order]),
    )
    return [CcInfo(linking_context = cc_common.create_linking_context(
        linker_inputs = depset([linker_input]),
    ))]

llvm_order_file = rule(
    implementation = _llvm_order_file_impl,
    cfg = None if bazel_features.rules.label_build_setting_has_scope else _scope_order_file,
    doc = """Ask the linker to lay out functions in the order listed in a file.

Add this target directly to the deps of a binary or shared library on
Linux or macOS. A reusable library would propagate the order to every
link that consumes it.

Supply a file or the output of llvm_profdata_order as src. To select the
order at build time, set src to @llvm//config:order_file. In that case
the linker uses its usual layout until you set --@llvm//config:order_file.
""",
    attrs = {
        "src": attr.label(
            mandatory = True,
            allow_files = True,
            doc = "One linker order file, or @llvm//config:order_file to select it on the command line (disabled by default).",
        ),
        "_linux": attr.label(default = "@platforms//os:linux"),
        "_macos": attr.label(default = "@platforms//os:macos"),
    },
    # rules_cc's graph aspect must see this owner when filtering dynamic_deps.
    provides = [CcInfo],
)
