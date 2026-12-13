"""Compiles runtime libraries in the stage0 configuration for later-stage runtimes."""

load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")

_LINKMODE = "//runtimes:linkmode"
_RUNTIME_STAGE = "//toolchain:runtime_stage"

def _stage0_deps_transition_impl(_settings, attr):
    return {
        _LINKMODE: attr.linkmode,
        _RUNTIME_STAGE: "stage0",
    }

_stage0_deps_transition = transition(
    implementation = _stage0_deps_transition_impl,
    inputs = [],
    outputs = [_LINKMODE, _RUNTIME_STAGE],
)

def _cc_runtime_stage0_deps_impl(ctx):
    return [
        cc_common.merge_cc_infos(cc_infos = [dep[CcInfo] for dep in ctx.attr.deps]),
        DefaultInfo(files = depset(transitive = [dep[DefaultInfo].files for dep in ctx.attr.deps])),
    ]

cc_runtime_stage0_deps = rule(
    doc = "Forwards deps compiled in the stage0 configuration with the linkmode their compile reads.",
    implementation = _cc_runtime_stage0_deps_impl,
    attrs = {
        "deps": attr.label_list(cfg = _stage0_deps_transition, providers = [CcInfo]),
        "linkmode": attr.string(mandatory = True, values = ["dynamic", "static"]),
    },
    provides = [CcInfo],
)
