"""A successful training run must not mask disabled profile use."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")

def _disabled_feature_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "requires the fdo_optimize feature")
    return analysistest.end(env)

disabled_feature_test = analysistest.make(
    _disabled_feature_test_impl,
    expect_failure = True,
)
