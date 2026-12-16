"""Train one indexed LLVM profile independently of the optimized product."""

load(":collect_profiles.bzl", "collect_profiles")
load(":merge_profiles.bzl", "merge_profiles")
load(":profile_input.bzl", "declare_native_profile")

visibility("//rules")

def declare_training(
        name,
        *,
        index_name,
        program,
        library,
        workloads,
        base_profile,
        instrumentation = None,
        **kwargs):
    """Share the collector and indexer with wrappers that keep their index private."""
    tags = kwargs.get("tags") or []
    collect_profiles(
        name = name + "_collect",
        program = program,
        library = library,
        workloads = workloads,
        base_profile = base_profile,
        exec_compatible_with = kwargs.get("exec_compatible_with"),
        exec_properties = kwargs.get("exec_properties"),
        tags = tags if "manual" in tags else tags + ["manual"],
        target_compatible_with = kwargs.get("target_compatible_with"),
        testonly = kwargs.get("testonly"),
        visibility = ["//visibility:private"],
    )
    merge_profiles(
        name = index_name,
        collection = name + "_collect",
        # CS instrumentation is independent of the base mode. Overriding it
        # here would reconfigure the base through the program's toolchain.
        instrumentation = None if base_profile else instrumentation,
        out = name + ".profdata",
        **kwargs
    )

def _llvm_fdo_profile_impl(name, program, library, workloads, instrumentation, base_profile, visibility, **kwargs):
    base = None
    if base_profile != None:
        if instrumentation and instrumentation != "ir":
            fail("Post-inlining training with base_profile requires IR instrumentation")

        # The instrument transition needs a native profile label before analysis.
        base = declare_native_profile(
            name = name + "_base_profile",
            index = name + "_base_index",
            src = base_profile,
            target_compatible_with = kwargs.get("target_compatible_with"),
        )
    declare_training(
        name,
        index_name = name,
        program = program,
        library = library,
        workloads = workloads,
        instrumentation = instrumentation,
        base_profile = base.profile if base else None,
        visibility = visibility,
        **kwargs
    )

llvm_fdo_profile = macro(
    implementation = _llvm_fdo_profile_impl,
    doc = "Run workloads on an instrumented program in opt mode and produce one indexed .profdata file.",
    inherit_attrs = merge_profiles,
    attrs = {
        "base_profile": attr.label(
            allow_single_file = [".profdata"],
            doc = "Use an indexed IR profile to guide inlining and collect context-sensitive counts in this round.",
        ),
        "collection": None,
        "instrumentation": attr.string(
            configurable = False,
            values = ["ir", "frontend", "ir_temporal"],
            doc = "Base instrumentation mode. Defaults to --@llvm//config:fdo_instrumentation. Post-inlining training always uses IR.",
        ),
        "library": attr.label(
            doc = "Shared library exercised by the program. It must appear in the program's direct dynamic_deps.",
        ),
        "out": None,
        "program": attr.label(mandatory = True, doc = "Executable to instrument and run for each workload."),
        "workloads": attr.label_list(mandatory = True, allow_empty = False, doc = "One or more llvm_workload targets."),
    },
)
