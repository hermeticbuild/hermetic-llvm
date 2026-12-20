"""Build a profiled shared library while preserving its linking identity."""

load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load(":optimization.bzl", "FDO_MACRO_ATTRS", "declare_fdo_profile", "fdo_rule_attrs", "optimized_target", "profile_output_groups")
load(":transitions.bzl", "prepare_library")

visibility("//rules/experimental")

def _fdo_shared_library_impl(ctx):
    if ctx.var["COMPILATION_MODE"] != "opt":
        fail("llvm_fdo_shared_library requires building its consumer with -c opt")
    target = optimized_target(ctx)
    return [
        target[DefaultInfo],
        target[CcSharedLibraryInfo],
        profile_output_groups(ctx),
    ]

_fdo_shared_library = rule(
    implementation = _fdo_shared_library_impl,
    attrs = fdo_rule_attrs(providers = [CcSharedLibraryInfo]),
    cfg = prepare_library,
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
        context_sensitive = context_sensitive,
        workloads = workloads,
        native_profile = labels.native_profile,
        profdata = labels.profdata,
        native_cs_profile = labels.native_cs_profile,
        cs_profdata = labels.cs_profdata,
        visibility = visibility,
        **kwargs
    )

llvm_fdo_shared_library = macro(
    implementation = _llvm_fdo_shared_library_impl,
    doc = """Build an optimized variant of a shared library using LLVM profile data.

Build the consuming program with -c opt so the library and its callers
agree on the compilation mode.

With workloads, Bazel instruments both target and its executable driver in
opt mode, runs the driver once per workload, and rebuilds the library with
the collected counts. Set context_sensitive = True to repeat training after
inlining.

To reuse existing counts, supply profile and optionally cs_profile, omitting
driver and workloads. Use the resulting library in a consumer's dynamic_deps.
The fdo_profile and, when present, cs_fdo_profile output groups expose the
indexed files separately.
""",
    inherit_attrs = _fdo_shared_library,
    attrs = FDO_MACRO_ATTRS | {
        "driver": attr.label(
            doc = "Required with workloads only. The executable must list the library in dynamic_deps and exercise it.",
        ),
    },
)
