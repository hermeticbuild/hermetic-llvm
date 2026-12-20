"""Supply an order file to the selected product's link."""

load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")

visibility("public")

def _llvm_order_file_impl(ctx):
    if not ctx.file.src:
        return [CcInfo()]
    order = ctx.file.src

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

_order_file = rule(
    implementation = _llvm_order_file_impl,
    attrs = {
        "src": attr.label(allow_single_file = True),
        "_linux": attr.label(default = "@platforms//os:linux"),
        "_macos": attr.label(default = "@platforms//os:macos"),
    },
    # rules_cc's graph aspect must see this owner when filtering dynamic_deps.
    provides = [CcInfo],
)

def _order_file_macro(name, src, visibility, **kwargs):
    # The producer may use the ordered binary itself as a build tool. Drop
    # that dependency before analysis. The alias keeps src configurable.
    native.alias(
        name = name + "_source",
        actual = src,
        tags = ["manual"],
        visibility = ["//visibility:private"],
    )
    _order_file(
        name = name,
        src = select({
            Label("//rules/private/fdo:tool_configuration"): None,
            "//conditions:default": ":" + name + "_source",
        }),
        visibility = visibility,
        **kwargs
    )

llvm_order_file = macro(
    implementation = _order_file_macro,
    inherit_attrs = _order_file,
    doc = """Ask the linker to lay out functions in the order listed in a file.

Add this target directly to the deps of a binary or shared library on
Linux or macOS. A reusable library would propagate the order to every
link that consumes it. Give connected links distinct llvm_order_file
targets even if they read the same source file.
""",
    attrs = {
        "src": attr.label(
            mandatory = True,
            allow_single_file = True,
            doc = "A linker order file or a target producing one, such as llvm_profdata_order.",
        ),
    },
)
