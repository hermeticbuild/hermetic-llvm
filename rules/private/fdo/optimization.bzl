"""Shared profile dependencies for optimized targets."""

load(":collect_profiles.bzl", "fdo_target", "require_features")
load(":profile_input.bzl", "declare_native_profile")
load(":training.bzl", "declare_training")
load(":transitions.bzl", "optimize")

visibility("private")

def optimized_target(ctx):
    """Check that the wrapped target can consume the selected profiles."""
    [target] = ctx.attr.target
    require_features(target, ["fdo_optimize", "cs_fdo_optimize"] if ctx.attr.native_cs_profile else ["fdo_optimize"])
    return target

def profile_output_groups(ctx, **groups):
    """Expose the indexed inputs separately so reuse preserves native CSFDO.

    Args:
        ctx: The FDO rule context.
        **groups: Additional output groups to expose.

    Returns:
        OutputGroupInfo with the profile groups and groups.
    """
    groups["fdo_profile"] = [ctx.file.profdata]
    if ctx.file.cs_profdata:
        groups["cs_fdo_profile"] = [ctx.file.cs_profdata]
    return OutputGroupInfo(**groups)

# The wrappers accept files. Only the private rules see native profile labels.
FDO_MACRO_ATTRS = {
    "context_sensitive": attr.bool(
        default = False,
        configurable = False,
        doc = "Run the same workloads again after inlining. Requires Bazel 9+ and --@llvm//config:fdo_instrumentation=ir (the default).",
    ),
    "cs_profdata": None,
    "cs_profile": attr.label(
        allow_single_file = [".profdata"],
        doc = "Indexed post-inlining counts to reuse alongside profile. Omit context_sensitive and workloads. Requires Bazel 9+.",
    ),
    "native_cs_profile": None,
    "native_profile": None,
    "profdata": None,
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
        "context_sensitive": attr.bool(),
        "cs_profdata": attr.label(allow_single_file = [".profdata"]),
        "native_cs_profile": attr.label(),
        "native_profile": attr.label(mandatory = True),
        "profdata": attr.label(mandatory = True, allow_single_file = [".profdata"]),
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
        native_base_profile = None):
    # Keep the existing private label. Callers may already use <name>_profdata
    # for a filegroup exporting the wrapper's fdo_profile output group.
    profdata_name = name + "_index"
    if profile == None:
        declare_training(
            name,
            profdata_name = profdata_name,
            program = program,
            native_base_profile = native_base_profile,
            library = library,
            workloads = workloads,
            **action_attrs
        )

    return declare_native_profile(
        name = name + "_profile",
        profdata_name = profdata_name,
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
        The native profile and .profdata labels for each round.
        The second pair is None when CSFDO is disabled.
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
            native_base_profile = base.native_profile,
        )
    return struct(
        native_profile = base.native_profile,
        profdata = base.profdata,
        native_cs_profile = cs.native_profile if cs else None,
        cs_profdata = cs.profdata if cs else None,
    )
