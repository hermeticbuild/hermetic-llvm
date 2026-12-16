"""Require a worker that can execute the instrumented target directly."""

load("@bazel_features//:features.bzl", "bazel_features")

visibility("private")

def _runner_impl(_ctx):
    return [platform_common.ToolchainInfo()]

_runner = rule(implementation = _runner_impl)

def declare_runner(name):
    # Earlier Bazel versions lack target-matching toolchains. Leave the
    # type unresolved there so unrelated builds continue to work.
    if bazel_features.toolchains.has_use_target_platform_constraints:
        _runner(name = name + "_impl")
        native.toolchain(
            name = name,
            toolchain = name + "_impl",
            toolchain_type = ":runner_type",
            use_target_platform_constraints = True,
        )
