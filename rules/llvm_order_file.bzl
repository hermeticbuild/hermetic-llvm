"""Supply an order file to the selected product's link."""

load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")

visibility("public")

def _llvm_order_file_impl(ctx):
    if ctx.attr.src.label == Label("//config:no_order_file"):
        return [CcInfo()]
    if len(ctx.files.src) != 1:
        fail("src must produce exactly one order file", attr = "src")
    order = ctx.files.src[0]
    if ctx.target_platform_has_constraint(ctx.attr._linux[platform_common.ConstraintValueInfo]):
        flag = "-Wl,--symbol-ordering-file=" + order.path
    elif ctx.target_platform_has_constraint(ctx.attr._macos[platform_common.ConstraintValueInfo]):
        flag = "-Wl,-order_file," + order.path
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
        user_link_flags = [flag],
        additional_inputs = depset([order]),
    )
    return [CcInfo(linking_context = cc_common.create_linking_context(
        linker_inputs = depset([linker_input]),
    ))]

llvm_order_file = rule(
    implementation = _llvm_order_file_impl,
    doc = """Apply a symbol order to a binary or shared library.

Add this target directly to the product's deps. A reusable library would
propagate the order to every link that consumes it.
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
