"""Record producer Bazel version as provenance, never as runtime compatibility."""

def _producer_version_impl(rctx):
    rctx.file("BUILD.bazel", """load("@bazel_lib//:bzl_library.bzl", "bzl_library")
bzl_library(name = "version", srcs = ["version.bzl"], visibility = ["//visibility:public"])
""")
    rctx.file("version.bzl", "BAZEL_VERSION = " + repr(native.bazel_version) + "\n")

producer_version = repository_rule(
    implementation = _producer_version_impl,
    # Bazel version is only available in repository context. Refresh on server
    # restarts rather than reusing another Bazel release's repository contents.
    local = True,
)
