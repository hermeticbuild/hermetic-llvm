"""Build a profiled shared library while preserving its linking identity."""

load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load(":optimization.bzl", "OPTIMIZATION_ATTRS", "declare_optimized_target", "optimized_attrs")
load(":transitions.bzl", "prepare")

visibility("//fdo")

def _optimized_shared_library_impl(ctx):
    [target] = ctx.attr.target
    return [
        target[DefaultInfo],
        target[CcSharedLibraryInfo],
        OutputGroupInfo(fdo_profile = [ctx.file.index]),
    ]

_optimized_shared_library = rule(
    implementation = _optimized_shared_library_impl,
    attrs = optimized_attrs(providers = [CcSharedLibraryInfo]),
    cfg = prepare,
    provides = [CcSharedLibraryInfo],
)

def _llvm_optimized_shared_library_impl(name, visibility, **kwargs):
    declare_optimized_target(
        name = name,
        product = _optimized_shared_library,
        visibility = visibility,
        **kwargs
    )

llvm_optimized_shared_library = macro(
    implementation = _llvm_optimized_shared_library_impl,
    doc = "Train a shared library through a driver using the configured LLVM instrumentation mode.",
    inherit_attrs = _optimized_shared_library,
    attrs = OPTIMIZATION_ATTRS | {
        "driver": attr.label(
            mandatory = True,
            doc = "Executable that lists the library in dynamic_deps and exercises it.",
        ),
    },
)
