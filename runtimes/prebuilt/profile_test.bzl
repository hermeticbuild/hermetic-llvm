"""Use the actual runtime-profile transition for every application build mode."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(":profile.bzl", "PROFILE_ATTRS", "build_profile", "runtime_profile")

_profile_probe = rule(
    implementation = lambda ctx: [BuildSettingInfo(value = json.encode(build_profile(ctx)))],
    attrs = PROFILE_ATTRS,
    fragments = ["apple"],
)

_application_configuration = transition(
    implementation = lambda _settings, attr: {
        "//command_line_option:compilation_mode": attr.application_mode,
        "//command_line_option:strip": attr.application_strip,
        "//command_line_option:fission": attr.application_fission,
        "//config:runtimes_optimization_mode": attr.runtime_policy,
        "//config:runtime_profile": str(Label(":_mode_sensitive_profile")),
    },
    inputs = [],
    outputs = [
        "//command_line_option:compilation_mode",
        "//command_line_option:strip",
        "//command_line_option:fission",
        "//config:runtimes_optimization_mode",
        "//config:runtime_profile",
    ],
)

_profile_case = rule(
    implementation = lambda ctx: [ctx.attr._probe[0][BuildSettingInfo]],
    attrs = {
        "application_mode": attr.string(mandatory = True),
        "application_strip": attr.string(mandatory = True),
        "application_fission": attr.string_list(),
        "runtime_policy": attr.string(mandatory = True),
        "_probe": attr.label(default = ":_profile_probe", cfg = _application_configuration),
        "_allowlist_function_transition": attr.label(default = "@bazel_tools//tools/allowlists/function_transition_allowlist"),
    },
)

def _profile_test_impl(ctx):
    env = analysistest.begin(ctx)
    profile = json.decode(analysistest.target_under_test(env)[BuildSettingInfo].value)
    asserts.equals(env, ctx.attr.expected_mode, profile["compilation_mode"])
    asserts.equals(env, ["-DPROFILE_" + ctx.attr.expected_mode.upper()], profile["options"]["copts"])
    asserts.equals(env, "never", profile["native_options"]["strip"])
    asserts.equals(env, ctx.attr.expected_fission, profile["native_options"]["fission"])
    return analysistest.end(env)

_profile_test = analysistest.make(
    _profile_test_impl,
    attrs = {"expected_mode": attr.string(), "expected_fission": attr.string_list()},
)

def profile_test_suite(name):
    # Loading the generic runtime profile must still work on Bazel releases
    # without custom rule-extension profiles. Do not instantiate that fixture.
    if not bazel_features.rules.rule_extension_apis_available:
        return []
    native.config_setting(name = "_runtime_profile_dbg", values = {"compilation_mode": "dbg"})
    native.config_setting(name = "_runtime_profile_opt", values = {"compilation_mode": "opt"})
    runtime_profile(
        name = "_mode_sensitive_profile",
        copts = select({
            ":_runtime_profile_dbg": ["-DPROFILE_DBG"],
            ":_runtime_profile_opt": ["-DPROFILE_OPT"],
            "//conditions:default": ["-DPROFILE_FASTBUILD"],
        }),
        tags = ["manual"],
        visibility = ["//visibility:public"],
    )
    _profile_probe(name = "_profile_probe", tags = ["manual"])
    tests = []
    for mode in ["fastbuild", "opt", "dbg"]:
        for policy, effective in [("optimized", "opt"), ("debug", "dbg")]:
            for strip in ["sometimes", "always", "never"]:
                test_name = "{}_{}_{}_{}".format(name, mode, policy, strip)
                _profile_case(
                    name = test_name + "_case",
                    application_mode = mode,
                    application_strip = strip,
                    runtime_policy = policy,
                    tags = ["manual"],
                )
                _profile_test(name = test_name, target_under_test = ":" + test_name + "_case", expected_mode = effective)
                tests.append(":" + test_name)
    for policy, effective in [("optimized", "opt"), ("debug", "dbg")]:
        for suffix, fission in [("off", []), ("opt", ["opt"]), ("dbg", ["dbg"]), ("opt_dbg", ["opt", "dbg"]), ("all", ["fastbuild", "opt", "dbg"])]:
            test_name = "{}_fission_{}_{}".format(name, policy, suffix)
            _profile_case(
                name = test_name + "_case",
                application_mode = "fastbuild",
                application_strip = "never",
                application_fission = fission,
                runtime_policy = policy,
                tags = ["manual"],
            )
            _profile_test(
                name = test_name,
                target_under_test = ":" + test_name + "_case",
                expected_mode = effective,
                expected_fission = [effective] if effective in fission else [],
            )
            tests.append(":" + test_name)
    native.test_suite(name = name, tests = tests)
    return [":" + name]
