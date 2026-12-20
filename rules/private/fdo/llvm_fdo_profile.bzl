"""Train one indexed LLVM profile independently of the optimized product."""

load(":merge_profiles.bzl", "merge_profiles")
load(":profile_input.bzl", "declare_native_profile")
load(":training.bzl", "declare_training")

visibility("//rules/experimental")

def _llvm_fdo_profile_impl(name, program, library, workloads, instrumentation, base_profile, visibility, **kwargs):
    base = None
    if base_profile != None:
        if instrumentation and instrumentation != "ir":
            fail("Post-inlining training with base_profile requires IR instrumentation")

        # The program's toolchain needs a native profile label before analysis.
        base = declare_native_profile(
            name = name + "_base_profile",
            profdata_name = name + "_base_index",
            src = base_profile,
            target_compatible_with = kwargs.get("target_compatible_with"),
        )
    declare_training(
        name,
        profdata_name = name,
        program = program,
        library = library,
        workloads = workloads,
        instrumentation = instrumentation,
        native_base_profile = base.native_profile if base else None,
        base_profdata = base.profdata if base else None,
        visibility = visibility,
        **kwargs
    )

llvm_fdo_profile = macro(
    implementation = _llvm_fdo_profile_impl,
    doc = """Build an indexed LLVM .profdata file by running a program on workloads.

Bazel builds program in opt mode with instrumentation enabled, runs it once
per workload on a worker compatible with the target platform, and merges
the recorded counts. Building this target stops after producing the profile.

Pass the result to llvm_fdo_binary or llvm_fdo_shared_library as profile.
With instrumentation = "ir_temporal", the same file also contains the
first-call traces that llvm_profdata_order uses to order functions.

For context-sensitive training, supply an indexed IR profile as base_profile.
The compiler uses its counts to guide inlining, then instruments the inlined
code. This round produces the second file to pass as cs_profile alongside
the original base profile.
""",
    inherit_attrs = merge_profiles,
    attrs = {
        "base_profile": attr.label(
            allow_single_file = [".profdata"],
            doc = "Use an indexed IR profile to guide inlining and collect context-sensitive counts in this round.",
        ),
        "base_profdata": None,
        "collection": None,
        "instrumentation": attr.string(
            configurable = False,
            values = ["ir", "frontend", "ir_temporal"],
            doc = "Choose ir, ir_temporal or frontend for this round, or inherit --@llvm//config:fdo_instrumentation. With base_profile, omit this attribute or use ir.",
        ),
        "library": attr.label(
            doc = "Shared library exercised by the program. It must appear in the program's direct dynamic_deps.",
        ),
        "out": None,
        "program": attr.label(
            mandatory = True,
            doc = "Executable to build and run. For a shared library, supply the driver that exercises it.",
        ),
        "workloads": attr.label_list(mandatory = True, allow_empty = False, doc = "One or more llvm_workload targets."),
    },
)
