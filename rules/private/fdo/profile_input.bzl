"""Adapt an indexed LLVM profile to the native C++ toolchain."""

load("@rules_cc//cc/toolchains:fdo_profile.bzl", "fdo_profile")
load(":transitions.bzl", "optimization_input")

visibility("private")

def _profile_input_impl(ctx):
    # Symbolic macros receive a select() even for an omitted workload list.
    if ctx.attr.workloads:
        fail("profile and workloads are mutually exclusive")
    return [DefaultInfo(files = depset([ctx.file.src]))]

_profile_input = rule(
    implementation = _profile_input_impl,
    # A generated profile may itself need the C++ toolchain.
    cfg = optimization_input,
    attrs = {
        "src": attr.label(mandatory = True, allow_single_file = [".profdata"]),
        "workloads": attr.label_list(),
    },
)

def declare_native_profile(name, *, profdata_name, target_compatible_with, src = None, workloads = None):
    """Expose the trained or supplied .profdata file to the C++ toolchain.

    Returns:
        The native fdo_profile label and the label providing its .profdata file.
    """
    private_attrs = {
        "tags": ["manual"],
        "target_compatible_with": target_compatible_with,
        # A non-test cc_toolchain consumes these labels even for a test-only wrapper.
        "testonly": False,
        "visibility": ["//visibility:private"],
    }
    if src != None:
        _profile_input(
            name = profdata_name,
            src = src,
            workloads = workloads,
            **private_attrs
        )
    fdo_profile(
        name = name,
        profile = profdata_name,
        **private_attrs
    )
    return struct(native_profile = name, profdata = profdata_name)
