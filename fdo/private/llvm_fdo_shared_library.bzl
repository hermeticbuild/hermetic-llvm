"""Build a profiled shared library while preserving its linking identity."""

load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load(":optimization.bzl", "FDO_MACRO_ATTRS", "declare_fdo_profile", "fdo_rule_attrs")
load(":transitions.bzl", "prepare")

visibility("//fdo")

def _fdo_shared_library_impl(ctx):
    [target] = ctx.attr.target
    return [
        target[DefaultInfo],
        target[CcSharedLibraryInfo],
        OutputGroupInfo(fdo_profile = [ctx.file.index]),
    ]

_fdo_shared_library = rule(
    implementation = _fdo_shared_library_impl,
    attrs = fdo_rule_attrs(providers = [CcSharedLibraryInfo]),
    cfg = prepare,
    provides = [CcSharedLibraryInfo],
)

def _llvm_fdo_shared_library_impl(name, target, driver, workloads, visibility, **kwargs):
    profile = declare_fdo_profile(name, program = driver, library = target, workloads = workloads, **kwargs)
    _fdo_shared_library(
        name = name,
        target = target,
        profile = profile.label,
        index = profile.index,
        visibility = visibility,
        **kwargs
    )

llvm_fdo_shared_library = macro(
    implementation = _llvm_fdo_shared_library_impl,
    doc = "Train a shared library through a driver using the configured LLVM instrumentation mode.",
    inherit_attrs = _fdo_shared_library,
    attrs = FDO_MACRO_ATTRS | {
        "driver": attr.label(
            mandatory = True,
            doc = "Executable that lists the library in dynamic_deps and exercises it.",
        ),
    },
)
