"""Exclude order-file producers from the execution configuration."""

load("@bazel_features//:features.bzl", "bazel_features")

visibility("private")

def _is_tool_impl(ctx):
    # Older Bazel releases need the same fallback as //config:defs.bzl.
    is_tool = ctx.configuration.is_tool_configuration() if bazel_features.rules.is_tool_configuration_public else "-exec" in ctx.genfiles_dir.path
    return [config_common.FeatureFlagInfo(value = str(is_tool))]

is_tool = rule(implementation = _is_tool_impl)
