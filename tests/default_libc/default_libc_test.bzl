"""Tests that every Linux target's default libc has a platform."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//constraints/libc:libc_versions.bzl", "default_libc")
load("//platforms:common.bzl", "LIBC_AWARE_TARGETS", "SUPPORTED_TARGETS")

def _default_libc_test_impl(ctx):
    env = unittest.begin(ctx)

    for target_os, target_cpu in SUPPORTED_TARGETS:
        if target_os != "linux":
            continue
        libc = default_libc(target_os, target_cpu)
        asserts.true(
            env,
            (target_os, target_cpu, libc) in LIBC_AWARE_TARGETS,
            "no {}_{}_{} platform".format(target_os, target_cpu, libc),
        )

    return unittest.end(env)

default_libc_test = unittest.make(_default_libc_test_impl)
