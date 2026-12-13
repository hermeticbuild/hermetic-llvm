"""Build a profiled shared library while preserving its linking identity."""

load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load(":optimization.bzl", "declare_optimized_target", "optimized_attrs")

visibility("//fdo")

def _optimized_shared_library_impl(ctx):
    [target] = ctx.attr.target
    return [
        target[DefaultInfo],
        target[CcSharedLibraryInfo],
        OutputGroupInfo(fdo_profile = ctx.attr.index[DefaultInfo].files),
    ]

_optimized_shared_library = rule(
    implementation = _optimized_shared_library_impl,
    attrs = optimized_attrs(providers = [CcSharedLibraryInfo]),
    provides = [CcSharedLibraryInfo],
)

def llvm_optimized_shared_library(name, *, target, driver, workloads, **kwargs):
    """Train a shared library through a driver that lists it in dynamic_deps."""
    declare_optimized_target(
        name = name,
        product = _optimized_shared_library,
        target = target,
        driver = driver,
        workloads = workloads,
        **kwargs
    )
