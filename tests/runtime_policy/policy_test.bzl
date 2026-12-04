"""Check real source-runtime transitions without any compiler or catalog."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@with_cfg.bzl", "with_cfg")
load("//toolchain/runtimes:with_cfg_runtimes_common.bzl", "configure_builder_for_runtimes")

_PolicyInfo = provider("Effective source-runtime settings after its real transition.", fields = ["mode", "optimization", "musl_linkage", "interpreter", "msan"])

def _probe_impl(ctx):
    return [_PolicyInfo(
        mode = ctx.var["COMPILATION_MODE"],
        optimization = ctx.attr.optimization[BuildSettingInfo].value,
        musl_linkage = ctx.attr.musl_linkage[BuildSettingInfo].value,
        interpreter = ctx.attr.interpreter[BuildSettingInfo].value,
        msan = ctx.attr.msan[BuildSettingInfo].value,
    )]

_probe = rule(
    implementation = _probe_impl,
    attrs = {
        "optimization": attr.label(default = "//config:runtimes_optimization_mode"),
        "musl_linkage": attr.label(default = "//config:musl_linkage"),
        "interpreter": attr.label(default = "//config:musl_dynamic_linker"),
        "msan": attr.label(default = "//config:msan"),
    },
)

# with_cfg requires both generated rules to be bound at module scope.
# buildifier: disable=unused-variable
_runtime_probe, _runtime_probe_internal = configure_builder_for_runtimes(
    with_cfg(_probe, extra_providers = [_PolicyInfo]),
    "stage0",
    inherit_sanitizers = ["msan"],
).build()

def _policy_test_impl(ctx):
    env = analysistest.begin(ctx)
    result = analysistest.target_under_test(env)[_PolicyInfo]
    asserts.equals(env, ctx.attr.optimization, result.optimization)
    asserts.equals(env, "dbg" if ctx.attr.optimization == "debug" else "opt", result.mode)
    asserts.equals(env, "dynamic", result.musl_linkage)
    asserts.equals(env, "", result.interpreter)
    asserts.true(env, result.msan, "C++ runtime transition must retain requested MSan")
    return analysistest.end(env)

def _make_policy_test(optimization, mode):
    return analysistest.make(
        _policy_test_impl,
        attrs = {"optimization": attr.string()},
        config_settings = {
            "//command_line_option:compilation_mode": mode,
            str(Label("//config:runtimes_optimization_mode")): optimization,
            str(Label("//config:msan")): True,
            str(Label("//config:musl_linkage")): "static",
            str(Label("//config:musl_dynamic_linker")): "/app/ld.so",
        },
    )

_optimized_opt_test = _make_policy_test("optimized", "opt")
_optimized_dbg_test = _make_policy_test("optimized", "dbg")
_optimized_fastbuild_test = _make_policy_test("optimized", "fastbuild")
_debug_opt_test = _make_policy_test("debug", "opt")
_debug_dbg_test = _make_policy_test("debug", "dbg")
_debug_fastbuild_test = _make_policy_test("debug", "fastbuild")

def runtime_policy_tests(name):
    _runtime_probe(name = "runtime_probe")
    tests = []
    for policy, mode, test in [
        ("optimized", "opt", _optimized_opt_test),
        ("optimized", "dbg", _optimized_dbg_test),
        ("optimized", "fastbuild", _optimized_fastbuild_test),
        ("debug", "opt", _debug_opt_test),
        ("debug", "dbg", _debug_dbg_test),
        ("debug", "fastbuild", _debug_fastbuild_test),
    ]:
        target = policy + "_from_" + mode
        test(name = target, optimization = policy, target_under_test = ":runtime_probe", tags = ["analysis"])
        tests.append(target)
    native.test_suite(name = name, tests = tests)
