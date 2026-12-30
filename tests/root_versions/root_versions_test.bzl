"""Unit tests for the versions an extension keeps for the root module's `versions` tag."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//private:root_versions.bzl", "keep_versions")

def _keeps_every_version_without_a_tag_test_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, ["2.17", "2.28", "2.39"], keep_versions(["2.17", "2.28", "2.39"], None, "2.28", "glibc"))
    return unittest.end(env)

keeps_every_version_without_a_tag_test = unittest.make(_keeps_every_version_without_a_tag_test_impl)

def _keeps_requested_versions_in_supported_order_test_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, ["2.28", "2.39"], keep_versions(["2.17", "2.28", "2.34", "2.39"], ["2.39", "2.28"], "2.28", "glibc"))
    asserts.equals(env, ["4.19"], keep_versions(["4.19", "5.15"], ["4.19"], None, "Linux headers"))
    return unittest.end(env)

keeps_requested_versions_in_supported_order_test = unittest.make(_keeps_requested_versions_in_supported_order_test_impl)
