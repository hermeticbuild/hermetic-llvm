"""Real musl source-runtime consumers, including the C demangler dependency."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts", "unittest")
load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@llvm//3rd_party/gcc:version.bzl", "DEFAULT_GCC_VERSION")
load("@llvm//toolchain/runtimes:with_cfg_runtimes_common.bzl", "configure_builder_for_runtimes")
load("@rules_cc//cc:cc_test.bzl", "cc_test")
load("@with_cfg.bzl", "with_cfg")

_PLATFORMS = {
    library: select({
        "@platforms//cpu:{}".format(cpu): [Label(":musl_{}_{}".format(cpu, library))]
        for cpu in ["aarch64", "x86_64"]
    } | {"//conditions:default": []})
    for library in ["libcxx", "libstdcxx"]
}

# with_cfg requires both generated rules to be bound at module scope.
# buildifier: disable=unused-variable
_libcxx_test, _libcxx_test_internal = with_cfg(cc_test).set("platforms", _PLATFORMS["libcxx"]).build()

# buildifier: disable=unused-variable
_libstdcxx_test, _libstdcxx_test_internal = with_cfg(cc_test).set("platforms", _PLATFORMS["libstdcxx"]).build()

def _msan_rejected_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "UNSUPPORTED MSAN CONFIGURATION: static musl libc")
    return analysistest.end(env)

_msan_libcxx_rejected_test = analysistest.make(
    _msan_rejected_test_impl,
    expect_failure = True,
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libcxx")),
        str(Label("@llvm//config:musl_linkage")): "static",
        str(Label("@llvm//config:msan")): True,
        str(Label("@llvm//config:host_msan")): False,
    },
)

_msan_libstdcxx_rejected_test = analysistest.make(
    _msan_rejected_test_impl,
    expect_failure = True,
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libstdcxx")),
        str(Label("@llvm//config:musl_linkage")): "static",
        str(Label("@llvm//config:msan")): True,
        str(Label("@llvm//config:host_msan")): False,
    },
)

def _msan_args_accepted_test_impl(ctx):
    env = analysistest.begin(ctx)
    return analysistest.end(env)

_msan_runtime_stage_test = analysistest.make(
    _msan_args_accepted_test_impl,
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libcxx")),
        str(Label("@llvm//config:msan")): True,
        str(Label("@llvm//config:host_msan")): False,
        str(Label("@llvm//toolchain:runtime_stage")): "stage0",
    },
)

_host_msan_target_args_test = analysistest.make(
    _msan_args_accepted_test_impl,
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libcxx")),
        str(Label("@llvm//config:msan")): False,
        str(Label("@llvm//config:host_msan")): True,
    },
)

_glibc_msan_args_test = analysistest.make(
    _msan_args_accepted_test_impl,
    config_settings = {
        "//command_line_option:platforms": str(Label("@llvm//platforms:linux_aarch64_gnu.2.17")),
        str(Label("@llvm//config:msan")): True,
        str(Label("@llvm//config:host_msan")): False,
    },
)

_dynamic_musl_msan_args_test = analysistest.make(
    _msan_args_accepted_test_impl,
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libcxx")),
        str(Label("@llvm//config:msan")): True,
        str(Label("@llvm//config:host_msan")): False,
        str(Label("@llvm//config:musl_linkage")): "dynamic",
    },
)

def _interpreter_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.equals(env, ctx.attr.expected, analysistest.target_under_test(env)[BuildSettingInfo].value)
    return analysistest.end(env)

_default_interpreter_test = analysistest.make(
    _interpreter_test_impl,
    attrs = {"expected": attr.string()},
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libcxx")),
        str(Label("@llvm//config:musl_dynamic_linker")): "",
        str(Label("@llvm//config:host_musl_dynamic_linker")): "/exec-only/ld.so",
    },
)

_custom_interpreter_test = analysistest.make(
    _interpreter_test_impl,
    attrs = {"expected": attr.string()},
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libcxx")),
        "//command_line_option:platform_suffix": "exec-worker",
        str(Label("@llvm//config:musl_dynamic_linker")): "/deployment with spaces/ld-musl.so",
        str(Label("@llvm//config:host_musl_dynamic_linker")): "/exec-only/ld.so",
    },
)

def _exec_setting_impl(ctx):
    return [BuildSettingInfo(value = ctx.attr.setting[config_common.FeatureFlagInfo].value)]

_exec_setting = rule(
    implementation = _exec_setting_impl,
    attrs = {"setting": attr.label(mandatory = True, cfg = "exec")},
)

_exec_setting_test = analysistest.make(
    _interpreter_test_impl,
    attrs = {"expected": attr.string()},
    config_settings = {
        str(Label("@llvm//config:musl_linkage")): "dynamic",
        str(Label("@llvm//config:host_musl_linkage")): "static",
        str(Label("@llvm//config:musl_dynamic_linker")): "/target-only/ld.so",
        str(Label("@llvm//config:host_musl_dynamic_linker")): "/exec-only/ld.so",
    },
)

def _invalid_interpreter_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "musl_dynamic_linker must be an absolute deployment path")
    return analysistest.end(env)

_relative_interpreter_test = analysistest.make(
    _invalid_interpreter_test_impl,
    expect_failure = True,
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libcxx")),
        str(Label("@llvm//config:musl_dynamic_linker")): "relative/ld-musl.so",
    },
)

_origin_interpreter_test = analysistest.make(
    _invalid_interpreter_test_impl,
    expect_failure = True,
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libcxx")),
        str(Label("@llvm//config:musl_dynamic_linker")): "/$ORIGIN/ld-musl.so",
    },
)

def _runtime_builder_policy_test_impl(ctx):
    env = unittest.begin(ctx)
    original = {
        str(Label("@llvm//config:musl_linkage")): "dynamic",
        str(Label("@llvm//config:host_musl_linkage")): "static",
        str(Label("@llvm//config:musl_dynamic_linker")): "/target/ld-musl.so",
        str(Label("@llvm//config:host_musl_dynamic_linker")): "/exec/ld-musl.so",
    }
    for executable in [False, True]:
        settings = dict(original)
        builder = struct(
            set = lambda key, value: settings.update({str(key): value}),
            extend = lambda key, value: settings.update({str(key): settings.get(str(key), []) + value}),
        )
        configure_builder_for_runtimes(builder, "stage1_hosted", executable = executable)
        asserts.equals(env, [], settings["copt"])
        asserts.equals(env, [], settings["host_linkopt"])
        asserts.true(env, "compilation_mode" in settings, "Runtime policy must own the compilation mode")
        if executable:
            asserts.false(env, "strip" in settings, "Executables retain their stripping policy")
        else:
            asserts.equals(env, "never", settings["strip"])
        for key, value in original.items():
            expected = value if executable or ":host_" in key else ("" if "dynamic_linker" in key else "static")
            asserts.equals(env, expected, settings[key], key)
    return unittest.end(env)

_runtime_builder_policy_test = unittest.make(_runtime_builder_policy_test_impl)

def musl_runtime_tests():
    _runtime_builder_policy_test(name = "musl_runtime_builder_policy_test", tags = ["analysis"])
    native.test_suite(
        name = "musl_shared_link_policy_test",
        tags = ["analysis"],
        tests = ["@llvm//runtimes/musl:shared_link_policy_test"],
    )

    # Test the actual selected argument graph directly: Bazel cannot reliably
    # propagate expected analysis failures through a failed ToolchainInfo.
    for library, test in [("libcxx", _msan_libcxx_rejected_test), ("libstdcxx", _msan_libstdcxx_rejected_test)]:
        test(
            name = "musl_{}_msan_rejected_test".format(library),
            tags = ["analysis"],
            target_under_test = "@llvm//toolchain/args:msan_flags",
            target_compatible_with = select({
                "@platforms//os:linux": [],
                "//conditions:default": ["@platforms//:incompatible"],
            }),
        )
    for name, test in [
        ("musl_msan_runtime_stage_test", _msan_runtime_stage_test),
        ("musl_host_msan_target_args_test", _host_msan_target_args_test),
        ("glibc_msan_args_test", _glibc_msan_args_test),
        ("musl_dynamic_msan_args_test", _dynamic_musl_msan_args_test),
    ]:
        test(
            name = name,
            tags = ["analysis"],
            target_under_test = "@llvm//toolchain/args:msan_flags",
            target_compatible_with = select({
                "@platforms//os:linux": [],
                "//conditions:default": ["@platforms//:incompatible"],
            }),
        )
    for name, test, expected in [
        ("musl_default_interpreter_test", _default_interpreter_test, ""),
        ("musl_custom_interpreter_test", _custom_interpreter_test, "/deployment with spaces/ld-musl.so"),
    ]:
        test(
            name = name,
            tags = ["analysis"],
            target_under_test = "@llvm//toolchain/args/linux:musl_interpreter",
            expected = expected,
        )
    for name, test in [("musl_relative_interpreter_test", _relative_interpreter_test), ("musl_origin_interpreter_test", _origin_interpreter_test)]:
        test(
            name = name,
            tags = ["analysis"],
            target_under_test = "@llvm//toolchain/args/linux:musl_interpreter",
        )
    for setting, expected in [("musl_linkage", "static"), ("musl_dynamic_linker", "/exec-only/ld.so")]:
        _exec_setting(
            name = setting + "_exec_setting",
            setting = "@llvm//config:" + setting + "_selected_config",
        )
        _exec_setting_test(
            name = setting + "_exec_setting_test",
            tags = ["analysis"],
            target_under_test = ":" + setting + "_exec_setting",
            expected = expected,
        )
    for library, test in [("libcxx", _libcxx_test), ("libstdcxx", _libstdcxx_test)]:
        for cpu in ["aarch64", "x86_64"]:
            native.platform(
                name = "musl_{}_{}".format(cpu, library),
                constraint_values = [
                    "@platforms//os:linux",
                    "@platforms//cpu:{}".format(cpu),
                    "@llvm//constraints/libc:musl",
                    "@llvm//constraints/cxxstdlib:{}".format(
                        "libstdcxx." + DEFAULT_GCC_VERSION if library == "libstdcxx" else library,
                    ),
                ],
            )
        test(
            name = "musl_{}_runtime_test".format(library),
            srcs = ["musl_runtime_test.cc"],
            # Compile the real wrapper against musl without linking its libc
            # interposition functions into this ordinary static consumer.
            # This catches unconditional pread64/off64_t references while
            # making no claim that fully static MSan executables work.
            data = [
                "@llvm-project//compiler-rt:sanitizer_common_symbolizer_compile_test_inputs",
                "@llvm//runtimes/musl:musl_libc.so",
            ] if library == "libcxx" else [],
            linkstatic = True,
            target_compatible_with = select({
                "@platforms//os:linux": [],
                "//conditions:default": ["@platforms//:incompatible"],
            }),
        )

        # These require a deployment interpreter chosen by the integration
        # driver, not a loader installed in /lib on the test machine.
        for program, src, linkstatic in [
            ("shared_clean", "musl_runtime_test.cc", False),
            ("static_fault", "msan_fail.cc", True),
            ("shared_fault", "msan_fail.cc", False),
        ]:
            test(
                name = "musl_{}_{}".format(library, program),
                srcs = [src],
                copts = ["-O1", "-g"],
                features = ["-strip_debug_symbols"],
                linkstatic = linkstatic,
                tags = ["manual"],
                target_compatible_with = ["@platforms//os:linux"],
            )
