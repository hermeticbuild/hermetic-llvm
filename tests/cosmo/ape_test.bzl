"""Tests that start a dual-architecture APE without an installed loader."""

load("@bazel_lib//lib:transitions.bzl", "platform_transition_filegroup")
load("@rules_shell//shell:sh_test.bzl", "sh_test")
load("//:apify.bzl", "apify_binary")
load("//:defs.bzl", "exec_test")
load("//platforms:common.bzl", "COSMO_TARGET_CPUS")
load("//prebuilt/cosmo:apify.bzl", "apify_with_source_loaders")

TEST_PLATFORMS = select({
    "@platforms//os:linux": [],
    "@platforms//os:macos": [],
    "//conditions:default": ["@platforms//:incompatible"],
})

def ape_test(name, binary, source_sdk, expected_output = ""):
    """Packages binary as name.com and declares name_test."""
    suffix = "_source" if source_sdk else ""
    for cpu in COSMO_TARGET_CPUS:
        platform_transition_filegroup(
            name = name + "_" + cpu,
            srcs = [binary],
            tags = ["manual"],
            target_platform = "//platforms:cosmo_" + cpu + suffix,
        )

    apify = apify_with_source_loaders if source_sdk else apify_binary
    apify(
        name = name,
        aarch64 = ":" + name + "_aarch64",
        x86_64 = ":" + name + "_x86_64",
        tags = ["manual"],
    )
    exec_test(
        name = name + "_test",
        size = "small",
        srcs = ["ape_test.sh"],
        args = ["$(rootpath :%s)" % name],
        env = {"EXPECTED_OUTPUT": expected_output},
        data = [":" + name],
        rule = sh_test,
        tags = ["manual"] if source_sdk else [],
        target_compatible_with = TEST_PLATFORMS,
    )
