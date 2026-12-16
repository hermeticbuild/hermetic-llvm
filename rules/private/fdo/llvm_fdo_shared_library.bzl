"""Build a profiled shared library while preserving its linking identity."""

load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load(":optimization.bzl", "FDO_MACRO_ATTRS", "declare_fdo_profile", "fdo_rule_attrs", "optimized_target", "profile_output_groups")
load(":transitions.bzl", "prepare")

visibility("//rules")

def _fdo_shared_library_impl(ctx):
    target = optimized_target(ctx)
    return [
        target[DefaultInfo],
        target[CcSharedLibraryInfo],
        profile_output_groups(ctx),
    ]

_fdo_shared_library = rule(
    implementation = _fdo_shared_library_impl,
    attrs = fdo_rule_attrs(providers = [CcSharedLibraryInfo]),
    cfg = prepare,
    provides = [CcSharedLibraryInfo],
)

def _llvm_fdo_shared_library_impl(name, target, driver, workloads, profile, context_sensitive, cs_profile, visibility, **kwargs):
    if profile == None and driver == None:
        fail("Training a shared library requires a driver")
    if profile != None and driver != None:
        fail("Omit driver when supplying a profile")
    labels = declare_fdo_profile(
        name,
        program = driver,
        library = target,
        workloads = workloads,
        profile = profile,
        context_sensitive = context_sensitive,
        cs_profile = cs_profile,
        **kwargs
    )
    _fdo_shared_library(
        name = name,
        target = target,
        profile = labels.profile,
        index = labels.index,
        cs_profile = labels.cs_profile,
        cs_index = labels.cs_index,
        visibility = visibility,
        **kwargs
    )

llvm_fdo_shared_library = macro(
    implementation = _llvm_fdo_shared_library_impl,
    doc = "Optimize a shared library using a training driver and workloads or an indexed LLVM profile.",
    inherit_attrs = _fdo_shared_library,
    attrs = FDO_MACRO_ATTRS | {
        "driver": attr.label(
            doc = "Required with workloads only. The executable must list the library in dynamic_deps and exercise it.",
        ),
    },
)
