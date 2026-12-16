"""Shared profile dependencies for optimized targets."""

load("@rules_cc//cc/toolchains:fdo_profile.bzl", "fdo_profile")
load(":collect_profiles.bzl", "collect_profiles", "fdo_target", "require_features")
load(":merge_profiles.bzl", "merge_profiles")
load(":profile_input.bzl", "profile_input")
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
        private_attrs,
        action_attrs,
        base_profile = None):
    if profile != None:
        profile_input(
            name = name + "_index",
            src = profile,
            workloads = workloads,
            **private_attrs
        )
    else:
        collect_profiles(
            name = name + "_collect",
            program = program,
            base_profile = base_profile,
            library = library,
            workloads = workloads,
            **action_attrs
        )
        merge_profiles(
            name = name + "_index",
            collection = name + "_collect",
            out = name + ".profdata",
            **action_attrs
        )

    fdo_profile(
        name = name + "_profile",
        profile = name + "_index",
        **private_attrs
    )
    return struct(profile = name + "_profile", index = name + "_index")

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

    private_attrs = {
        "tags": ["manual"],
        "target_compatible_with": kwargs.get("target_compatible_with", []),
        # A non-test cc_toolchain consumes the profile. Bazel enforces
        # that its inputs are non-test even for a test-only wrapper.
        "testonly": False,
        "visibility": ["//visibility:private"],
    }

    # Training and indexing own the actions. Pass tags through so Bazel
    # applies the same execution requirements as on the public target.
    tags = kwargs.get("tags") or []
    action_attrs = private_attrs | {
        "exec_compatible_with": kwargs.get("exec_compatible_with"),
        "exec_properties": kwargs.get("exec_properties"),
        "tags": tags if "manual" in tags else tags + ["manual"],
    }
    base = _declare_profile(
        name,
        profile = profile,
        program = program,
        library = library,
        workloads = workloads,
        private_attrs = private_attrs,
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
            private_attrs = private_attrs,
            action_attrs = action_attrs,
            base_profile = base.profile,
        )
    return struct(
        profile = base.profile,
        index = base.index,
        cs_profile = cs.profile if cs else None,
        cs_index = cs.index if cs else None,
    )
