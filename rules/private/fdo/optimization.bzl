"""Shared profile dependencies for optimized targets."""

load("@rules_cc//cc/toolchains:fdo_profile.bzl", "fdo_profile")
load(":collect_profiles.bzl", "collect_profiles")
load(":merge_profiles.bzl", "merge_profiles")
load(":profile_input.bzl", "profile_input")
load(":transitions.bzl", "optimize")

visibility("private")

def _check_profile_use_impl(target, ctx):
    # A transition only sees command-line features. The target or its
    # package can disable profile use even after successful training.
    if "fdo_optimize" in ctx.disabled_features:
        fail("Optimizing %s requires the fdo_optimize feature" % target.label)
    return []

_check_profile_use = aspect(implementation = _check_profile_use_impl)

# The wrapper accepts a file. Only the private rule sees the native profile.
FDO_MACRO_ATTRS = {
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
        "index": attr.label(mandatory = True, allow_single_file = [".profdata"]),
        "profile": attr.label(mandatory = True),
        "target": attr.label(
            mandatory = True,
            cfg = optimize,
            aspects = [_check_profile_use],
            doc = "The target to optimize. Configurable labels are selected in opt mode.",
            **target_kwargs
        ),
    }

def _train(name, program, library, workloads, private, kwargs):
    # Training and indexing own the actions. Pass tags through so Bazel
    # applies the same execution requirements as on the public target.
    tags = kwargs.get("tags") or []
    action_attrs = private | {
        "exec_compatible_with": kwargs.get("exec_compatible_with"),
        "exec_properties": kwargs.get("exec_properties"),
        "tags": tags if "manual" in tags else tags + ["manual"],
    }
    collect_profiles(
        name = name + "_collect",
        program = program,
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

def declare_fdo_profile(name, *, program, workloads, profile, library = None, **kwargs):
    """Declare a native FDO profile from a supplied file or training workloads.

    Returns:
        A struct with the native FDO profile label and the indexed file label.
    """
    private = {
        "tags": ["manual"],
        "target_compatible_with": kwargs.get("target_compatible_with", []),
        # A non-test cc_toolchain consumes the profile. Bazel enforces
        # that its inputs are non-test even for a test-only wrapper.
        "testonly": False,
        "visibility": ["//visibility:private"],
    }
    if profile != None:
        profile_input(
            name = name + "_index",
            src = profile,
            workloads = workloads,
            **private
        )
    else:
        _train(name, program, library, workloads, private, kwargs)

    fdo_profile(
        name = name + "_profile",
        profile = name + "_index",
        **private
    )
    return struct(profile = name + "_profile", index = name + "_index")
