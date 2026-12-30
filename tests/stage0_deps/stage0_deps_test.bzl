"""Tests that a stage1 shared runtime compiles its deps with the stage0 static runtime."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@with_cfg.bzl", "with_cfg")
load("//toolchain/runtimes:with_cfg_runtimes_common.bzl", "configure_builder_for_runtimes")

def _cc_probe_impl(ctx):
    out = ctx.actions.declare_file(ctx.label.name + ".txt")
    ctx.actions.write(out, "")
    return [CcInfo(), DefaultInfo(files = depset([out]))]

cc_probe = rule(
    implementation = _cc_probe_impl,
)

def _deps_files_impl(ctx):
    return [DefaultInfo(files = depset(transitive = [dep[DefaultInfo].files for dep in ctx.attr.deps]))]

_deps_files = rule(
    implementation = _deps_files_impl,
    attrs = {"deps": attr.label_list()},
)

stage0_static_deps, _stage0_static_deps_internal = configure_builder_for_runtimes(
    with_cfg(_deps_files),
    "stage0",
).build()

stage1_shared_deps, _stage1_shared_deps_internal = configure_builder_for_runtimes(
    with_cfg(_deps_files),
    "stage1",
    "dynamic",
).build()

Stage0DepsRootsInfo = provider(
    doc = "Output roots of the probe reached through a static and a shared runtime.",
    fields = ["shared", "static"],
)

def _roots(target):
    return [file.root.path for file in target[DefaultInfo].files.to_list()]

def _stage0_deps_roots_impl(ctx):
    return [Stage0DepsRootsInfo(
        shared = _roots(ctx.attr.shared),
        static = _roots(ctx.attr.static),
    )]

stage0_deps_roots = rule(
    implementation = _stage0_deps_roots_impl,
    attrs = {
        "shared": attr.label(),
        "static": attr.label(),
    },
)

def _stage0_deps_test_impl(ctx):
    env = analysistest.begin(ctx)
    roots = analysistest.target_under_test(env)[Stage0DepsRootsInfo]
    asserts.equals(env, roots.static, roots.shared)
    return analysistest.end(env)

stage0_deps_test = analysistest.make(_stage0_deps_test_impl)
