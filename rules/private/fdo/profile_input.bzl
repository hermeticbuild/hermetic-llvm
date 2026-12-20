"""Adapt an indexed LLVM profile to the native C++ toolchain."""

load("@rules_cc//cc/toolchains:fdo_profile.bzl", "fdo_profile")
load(":transitions.bzl", "collect")

visibility("private")

ProfileInfo = provider(
    doc = "Known provenance of an indexed profile.",
    fields = {"base": "Base profile File for CS counts, or None.", "kind": "Instrumentation used to collect these counts."},
)

def _profile_input_impl(ctx):
    providers = [DefaultInfo(files = depset([ctx.file.src]))]
    if ProfileInfo in ctx.attr.src:
        providers.append(ctx.attr.src[ProfileInfo])
    return providers

_profile_input = rule(
    implementation = _profile_input_impl,
    # A generated profile may itself need the C++ toolchain.
    cfg = collect,
    attrs = {
        "src": attr.label(mandatory = True, allow_single_file = [".profdata"]),
    },
)

def declare_profile_adapters():
    """Share a native adapter for each role of a supplied profile pair."""
    native.filegroup(name = "unused", tags = ["manual"])
    for role in ["base", "cs"]:
        native.label_setting(
            name = role + "_input",
            build_setting_default = ":unused",
            tags = ["manual"],
        )
        declare_native_profile(
            name = role + "_adapter",
            profdata_name = role + "_index",
            src = ":" + role + "_input",
            target_compatible_with = None,
        )

def declare_native_profile(name, *, profdata_name, target_compatible_with, src = None):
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
            **private_attrs
        )
    fdo_profile(
        name = name,
        profile = profdata_name,
        **private_attrs
    )
    return struct(native_profile = name, profdata = profdata_name)
