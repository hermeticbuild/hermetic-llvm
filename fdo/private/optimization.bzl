"""Shared profile dependencies for optimized targets."""

load("@rules_cc//cc/toolchains:fdo_profile.bzl", "fdo_profile")
load(":collect_profiles.bzl", "collect_profiles")
load(":merge_profiles.bzl", "merge_profiles")
load(":transitions.bzl", "optimize")

visibility("private")

def _check_profile_use_impl(target, ctx):
    # A transition only sees command-line features. The target or its
    # package can disable profile use even after successful training.
    if "fdo_optimize" in ctx.disabled_features:
        fail("Optimizing %s requires the fdo_optimize feature" % target.label)
    return []

_check_profile_use = aspect(implementation = _check_profile_use_impl)

# Inherit the product's target and common attributes. The macro supplies
# both profile labels, so neither is a caller-facing attribute.
OPTIMIZATION_ATTRS = {
    "index": None,
    "profile": None,
    "workloads": attr.label_list(
        mandatory = True,
        allow_empty = False,
        doc = "Workloads to run on the instrumented program.",
    ),
}

def optimized_attrs(**target_kwargs):
    """Attributes shared by the rules that expose the final product."""
    return {
        "index": attr.label(mandatory = True, allow_single_file = [".profdata"]),
        "profile": attr.label(mandatory = True),
        "target": attr.label(
            mandatory = True,
            cfg = optimize,
            aspects = [_check_profile_use],
            doc = "The target to train and rebuild. Configurable labels are selected in opt mode.",
            **target_kwargs
        ),
    }

def declare_optimized_target(name, *, product, target, workloads, visibility, driver = None, **kwargs):
    """Wire the product and its profile output group to one training run per workload."""
    private = {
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
    action_attrs = private | {
        "exec_compatible_with": kwargs.get("exec_compatible_with"),
        "exec_properties": kwargs.get("exec_properties"),
        "tags": tags if "manual" in tags else tags + ["manual"],
    }
    collect_profiles(
        name = name + "_collect",
        program = driver if driver != None else target,
        library = target if driver != None else None,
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
        **private
    )
    product(
        name = name,
        target = target,
        profile = name + "_profile",
        index = name + "_index",
        visibility = visibility,
        **kwargs
    )
