"""Shared profile dependencies for optimized targets."""

load(":collect_profiles.bzl", "fdo_target", "require_features")
load(":llvm_fdo_profile.bzl", "declare_training")
load(":profile_input.bzl", "declare_native_profile")
load(":transitions.bzl", "optimize")

visibility("private")

def optimized_target(ctx):
    """Check that the wrapped target can consume the selected profiles."""
    [target] = ctx.attr.target
    require_features(target, ["fdo_optimize", "cs_fdo_optimize"] if ctx.attr.cs_profile else ["fdo_optimize"])
    return target

def profile_output_groups(ctx):
    """Expose the indexed inputs separately so reuse preserves native CSFDO."""
    if ctx.file.cs_index:
        return OutputGroupInfo(
            fdo_profile = [ctx.file.index],
            cs_fdo_profile = [ctx.file.cs_index],
        )
    return OutputGroupInfo(fdo_profile = [ctx.file.index])

# The wrappers accept files. Only the private rules see native profile labels.
FDO_MACRO_ATTRS = {
    "cs_index": None,
    "context_sensitive": attr.bool(
        default = False,
        configurable = False,
        doc = "Run the same workloads again after inlining. Requires Bazel 9+ and IR instrumentation.",
    ),
    "cs_profile": attr.label(
        allow_single_file = [".profdata"],
        doc = "Indexed post-inlining counts to reuse alongside the base profile. Omit context_sensitive and workloads.",
    ),
    "index": None,
    "profile": attr.label(
        allow_single_file = [".profdata"],
        doc = "An indexed LLVM .profdata file or a target producing one, in place of workloads.",
    ),
    "workloads": attr.label_list(
        doc = "One or more workloads to run on the instrumented program when profile is omitted.",
    ),
}

def fdo_rule_attrs(**target_kwargs):
    """Attributes shared by the binary and shared library rules."""
    return {
        "cs_index": attr.label(allow_single_file = [".profdata"]),
        "cs_profile": attr.label(),
        "index": attr.label(mandatory = True, allow_single_file = [".profdata"]),
        "profile": attr.label(mandatory = True),
        "target": attr.label(
            mandatory = True,
            cfg = optimize,
            aspects = [fdo_target],
            doc = "The target to optimize. Configurable labels are selected in opt mode.",
            **target_kwargs
        ),
    }

def _declare_profile(
        name,
        *,
        profile,
        program,
        library,
        workloads,
        action_attrs,
        base_profile = None):
    if profile == None:
        declare_training(
            name,
            index_name = name + "_index",
            program = program,
            base_profile = base_profile,
            library = library,
            workloads = workloads,
            **action_attrs
        )

    return declare_native_profile(
        name = name + "_profile",
        index = name + "_index",
        src = profile,
        workloads = workloads,
        target_compatible_with = action_attrs["target_compatible_with"],
    )

def declare_fdo_profile(
        name,
        *,
        program,
        workloads,
        profile,
        context_sensitive,
        cs_profile,
        library = None,
        **kwargs):
    """Declare the native profiles and indexed files for both wrapper rules.

    Returns:
        A struct with the base profile and index labels. The corresponding
        cs_profile and cs_index fields are None when CSFDO is disabled.
    """
    if cs_profile != None and profile == None:
        fail("cs_profile requires a base profile supplied with profile")
    if context_sensitive and profile != None:
        fail("context_sensitive is for workload training. To reuse profiles, supply profile and cs_profile without context_sensitive")

    # Training and indexing own the actions. Pass tags through so Bazel
    # applies the same execution requirements as on the public target.
    tags = kwargs.get("tags") or []
    action_attrs = {
        "exec_compatible_with": kwargs.get("exec_compatible_with"),
        "exec_properties": kwargs.get("exec_properties"),
        "tags": tags if "manual" in tags else tags + ["manual"],
        "target_compatible_with": kwargs.get("target_compatible_with"),
        "testonly": False,
        "visibility": ["//visibility:private"],
    }
    base = _declare_profile(
        name,
        profile = profile,
        program = program,
        library = library,
        workloads = workloads,
        action_attrs = action_attrs,
    )
    cs = None
    if context_sensitive or cs_profile != None:
        cs = _declare_profile(
            name + "_cs",
            profile = cs_profile,
            program = program,
            library = library,
            workloads = workloads,
            action_attrs = action_attrs,
            base_profile = base.profile,
        )
    return struct(
        profile = base.profile,
        index = base.index,
        cs_profile = cs.profile if cs else None,
        cs_index = cs.index if cs else None,
    )
