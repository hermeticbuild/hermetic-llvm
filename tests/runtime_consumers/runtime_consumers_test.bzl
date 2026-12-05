"""Tests that the target and the exec consumers of a platform share each runtime, built with the consumer MSVC CRT."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@with_cfg.bzl", "with_cfg")
load("//toolchain/runtimes:runtime_configuration.bzl", "runtime_target")
load("//toolchain/runtimes:with_cfg_runtimes_common.bzl", "configure_builder_for_runtimes")

def _bin_dir_probe_impl(ctx):
    out = ctx.actions.declare_file(ctx.label.name + ".txt")
    ctx.actions.write(out, "")
    return [DefaultInfo(files = depset([out]))]

bin_dir_probe = rule(
    implementation = _bin_dir_probe_impl,
)

# buildifier: disable=unused-variable
_runtime_bin_dir_probe, _runtime_bin_dir_probe_internal = configure_builder_for_runtimes(
    with_cfg(bin_dir_probe),
    "stage0",
).build()

runtime_bin_dir_probe = runtime_target(_runtime_bin_dir_probe)

ConsumerRootsInfo = provider(
    doc = "Output roots of the runtimes reached from a target and an exec consumer.",
    fields = ["exec", "target"],
)

def _roots(targets):
    return sorted({
        file.root.path: None
        for target in targets
        for file in target[DefaultInfo].files.to_list()
    }.keys())

def _consumer_roots_impl(ctx):
    return [ConsumerRootsInfo(
        exec = _roots(ctx.attr.exec_runtimes),
        target = _roots(ctx.attr.runtimes),
    )]

_consumer_roots = rule(
    implementation = _consumer_roots_impl,
    attrs = {
        "exec_runtimes": attr.label_list(cfg = "exec"),
        "runtimes": attr.label_list(),
    },
)

def consumer_roots(name, runtimes, **kwargs):
    """Reaches `runtimes` from the target and the exec configuration."""
    _consumer_roots(
        name = name,
        exec_runtimes = runtimes,
        runtimes = runtimes,
        **kwargs
    )

def _runtime_consumers_test_impl(ctx):
    env = analysistest.begin(ctx)
    roots = analysistest.target_under_test(env)[ConsumerRootsInfo]
    asserts.true(env, len(roots.target) > 0, "no runtime outputs")
    asserts.equals(env, roots.target, roots.exec)
    return analysistest.end(env)

# Drop extra execution platforms (`--config remote` adds the RBE platform) so the
# exec configuration resolves to the same platform as the target one.
runtime_consumers_test = analysistest.make(
    _runtime_consumers_test_impl,
    config_settings = {
        "//command_line_option:extra_execution_platforms": [],
    },
)

def _crt_probe_impl(ctx):
    crt = "static_crt" if "static_link_msvcrt" in ctx.features else "dynamic_crt"
    out = ctx.actions.declare_file("{}.{}.txt".format(ctx.label.name, crt))
    ctx.actions.write(out, "")
    return [DefaultInfo(files = depset([out]))]

_crt_probe = rule(
    implementation = _crt_probe_impl,
)

# buildifier: disable=unused-variable
_runtime_crt_probe, _runtime_crt_probe_internal = configure_builder_for_runtimes(
    with_cfg(_crt_probe),
    "stage1",
).build()

runtime_crt_probe = runtime_target(_runtime_crt_probe)

def _runtime_msvc_crt_test_impl(ctx):
    env = analysistest.begin(ctx)
    files = analysistest.target_under_test(env)[DefaultInfo].files.to_list()
    asserts.equals(env, ["static_crt"], [file.basename.split(".")[-2] for file in files])
    return analysistest.end(env)

runtime_msvc_crt_test = analysistest.make(
    _runtime_msvc_crt_test_impl,
    config_settings = {
        "//command_line_option:features": ["-dynamic_link_msvcrt", "static_link_msvcrt"],
    },
)
