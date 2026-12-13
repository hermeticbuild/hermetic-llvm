"""Build a profiled variant of an existing binary or shared library."""

load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load("@rules_cc//cc/toolchains:fdo_profile.bzl", "fdo_profile")
load(":collect.bzl", "collect_profiles")
load(":merge.bzl", "merge_profiles")
load(":transitions.bzl", "optimize")

def _check_profile_use_impl(target, ctx):
    # A transition only sees command-line features. The target or its
    # package can disable profile use even after successful training.
    if "fdo_optimize" in ctx.disabled_features:
        fail("Optimizing %s requires the fdo_optimize feature" % target.label)
    return []

_check_profile_use = aspect(implementation = _check_profile_use_impl)

def _optimized_binary_impl(ctx):
    [target] = ctx.attr.target
    actual = target[DefaultInfo]
    executable = actual.files_to_run.executable
    name = ctx.label.name
    if executable.extension == "exe" and not name.endswith(".exe"):
        name += ".exe"
    output = ctx.actions.declare_file(name)
    ctx.actions.symlink(output = output, target_file = executable, is_executable = True)
    providers = [
        DefaultInfo(executable = output, runfiles = actual.default_runfiles),
        OutputGroupInfo(fdo_profile = ctx.attr.index[DefaultInfo].files),
    ]
    if RunEnvironmentInfo in target:
        providers.append(target[RunEnvironmentInfo])
    return providers

def _optimized_shared_library_impl(ctx):
    [target] = ctx.attr.target
    return [
        target[DefaultInfo],
        target[CcSharedLibraryInfo],
        OutputGroupInfo(fdo_profile = ctx.attr.index[DefaultInfo].files),
    ]

_PROFILE_ATTRS = {
    "index": attr.label(mandatory = True, allow_single_file = [".profdata"]),
    "profile": attr.label(mandatory = True),
}

_optimized_binary = rule(
    implementation = _optimized_binary_impl,
    attrs = dict(_PROFILE_ATTRS, target = attr.label(
        mandatory = True,
        cfg = optimize,
        executable = True,
        aspects = [_check_profile_use],
    )),
    executable = True,
)

_optimized_shared_library = rule(
    implementation = _optimized_shared_library_impl,
    attrs = dict(_PROFILE_ATTRS, target = attr.label(
        mandatory = True,
        cfg = optimize,
        providers = [CcSharedLibraryInfo],
        aspects = [_check_profile_use],
    )),
    provides = [CcSharedLibraryInfo],
)

def _declare(name, target, workloads, driver, product, kwargs):
    private = {
        "tags": ["manual"],
        "target_compatible_with": kwargs.get("target_compatible_with", []),
        # A non-test cc_toolchain consumes the profile. Bazel enforces
        # that its inputs are non-test even for a test-only wrapper.
        "testonly": False,
        "visibility": ["//visibility:private"],
    }
    collect_profiles(
        name = name + "_collect",
        program = driver if driver != None else target,
        library = target if driver != None else None,
        workloads = workloads,
        **private
    )
    merge_profiles(
        name = name + "_index",
        collection = name + "_collect",
        out = name + ".profdata",
        **private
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
        **kwargs
    )

def llvm_optimized_binary(name, *, target, workloads, **kwargs):
    """Train and rebuild an existing executable using LLVM IR profiles."""
    _declare(name, target, workloads, None, _optimized_binary, kwargs)

def llvm_optimized_shared_library(name, *, target, driver, workloads, **kwargs):
    """Train a shared library through a driver that lists it in dynamic_deps."""
    _declare(name, target, workloads, driver, _optimized_shared_library, kwargs)
