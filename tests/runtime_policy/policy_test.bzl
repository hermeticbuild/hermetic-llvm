"""Check real source-runtime transitions without any compiler or catalog."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@with_cfg.bzl", "with_cfg")
load("//toolchain/runtimes:with_cfg_runtimes_common.bzl", "configure_builder_for_runtimes")

_PolicyInfo = provider("Effective source-runtime settings after its real transition.", fields = ["mode", "optimization", "musl_linkage", "interpreter", "host_linkage", "host_interpreter", "msan"])

def _probe_impl(ctx):
    return [_PolicyInfo(
        mode = ctx.var["COMPILATION_MODE"],
        optimization = ctx.attr.optimization[BuildSettingInfo].value,
        musl_linkage = ctx.attr.musl_linkage[BuildSettingInfo].value,
        interpreter = ctx.attr.interpreter[BuildSettingInfo].value,
        host_linkage = ctx.attr.host_linkage[BuildSettingInfo].value,
        host_interpreter = ctx.attr.host_interpreter[BuildSettingInfo].value,
        msan = ctx.attr.msan[BuildSettingInfo].value,
    )]

_probe = rule(
    implementation = _probe_impl,
    attrs = {
        "optimization": attr.label(default = "//config:runtimes_optimization_mode"),
        "musl_linkage": attr.label(default = "//config:musl_linkage"),
        "interpreter": attr.label(default = "//config:musl_dynamic_linker"),
        "host_linkage": attr.label(default = "//config:host_musl_linkage"),
        "host_interpreter": attr.label(default = "//config:host_musl_dynamic_linker"),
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

# buildifier: disable=unused-variable
_msvc_probe, _msvc_probe_internal = configure_builder_for_runtimes(
    with_cfg(_probe, extra_providers = [_PolicyInfo]),
    "stage0",
    msvc = True,
).build()

def _policy_test_impl(ctx):
    env = analysistest.begin(ctx)
    result = analysistest.target_under_test(env)[_PolicyInfo]
    asserts.equals(env, ctx.attr.optimization, result.optimization)
    asserts.equals(env, ctx.attr.expected_mode, result.mode)
    asserts.equals(env, "static", result.musl_linkage)
    asserts.equals(env, "", result.interpreter)
    asserts.equals(env, "dynamic", result.host_linkage)
    asserts.equals(env, "/worker/ld.so", result.host_interpreter)
    asserts.equals(env, ctx.attr.inherit_msan, result.msan)
    return analysistest.end(env)

def _make_policy_test(optimization, mode, msvc = False):
    expected_mode = "dbg" if optimization == "debug" else "opt"
    if msvc:
        expected_mode = mode
    return analysistest.make(
        _policy_test_impl,
        attrs = {
            "optimization": attr.string(),
            "expected_mode": attr.string(default = expected_mode),
            "inherit_msan": attr.bool(default = not msvc),
        },
        config_settings = {
            "//command_line_option:platforms": str(Label("//platforms:windows_x86_64_msvc" if msvc else "//platforms:linux_x86_64")),
            "//command_line_option:compilation_mode": mode,
            str(Label("//config:runtimes_optimization_mode")): optimization,
            str(Label("//config:msan")): True,
            str(Label("//config:musl_linkage")): "dynamic",
            str(Label("//config:musl_dynamic_linker")): "/app/ld.so",
            str(Label("//config:host_musl_linkage")): "dynamic",
            str(Label("//config:host_musl_dynamic_linker")): "/worker/ld.so",
        },
    )

_optimized_opt_test = _make_policy_test("optimized", "opt")
_optimized_dbg_test = _make_policy_test("optimized", "dbg")
_optimized_fastbuild_test = _make_policy_test("optimized", "fastbuild")
_debug_opt_test = _make_policy_test("debug", "opt")
_debug_dbg_test = _make_policy_test("debug", "dbg")
_debug_fastbuild_test = _make_policy_test("debug", "fastbuild")
_msvc_optimized_dbg_test = _make_policy_test("optimized", "dbg", msvc = True)
_msvc_debug_opt_test = _make_policy_test("debug", "opt", msvc = True)
_msvc_debug_fastbuild_test = _make_policy_test("debug", "fastbuild", msvc = True)

def runtime_policy_tests(name):
    _runtime_probe(name = "runtime_probe")
    _msvc_probe(name = "msvc_probe")
    native.alias(
        name = "selected_probe",
        actual = select({
            "//constraints/windows/abi:msvc": ":msvc_probe",
            "//conditions:default": ":runtime_probe",
        }),
    )
    tests = []
    for policy, mode, test in [
        ("optimized", "opt", _optimized_opt_test),
        ("optimized", "dbg", _optimized_dbg_test),
        ("optimized", "fastbuild", _optimized_fastbuild_test),
        ("debug", "opt", _debug_opt_test),
        ("debug", "dbg", _debug_dbg_test),
        ("debug", "fastbuild", _debug_fastbuild_test),
        ("optimized", "msvc_dbg", _msvc_optimized_dbg_test),
        ("debug", "msvc_opt", _msvc_debug_opt_test),
        ("debug", "msvc_fastbuild", _msvc_debug_fastbuild_test),
    ]:
        target = policy + "_from_" + mode
        test(name = target, optimization = policy, target_under_test = ":selected_probe", tags = ["analysis"])
        tests.append(target)
    native.test_suite(name = name, tests = tests)
