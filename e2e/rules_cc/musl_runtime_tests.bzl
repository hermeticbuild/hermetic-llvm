"""Real musl source-runtime consumers, including the C demangler dependency."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@llvm//3rd_party/gcc:version.bzl", "DEFAULT_GCC_VERSION")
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
    asserts.expect_failure(env, "UNSUPPORTED MSAN CONFIGURATION: musl applications are currently fully static")
    return analysistest.end(env)

_msan_libcxx_rejected_test = analysistest.make(
    _msan_rejected_test_impl,
    expect_failure = True,
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libcxx")),
        str(Label("@llvm//config:msan")): True,
        str(Label("@llvm//config:host_msan")): False,
    },
)

_msan_libstdcxx_rejected_test = analysistest.make(
    _msan_rejected_test_impl,
    expect_failure = True,
    config_settings = {
        "//command_line_option:platforms": str(Label(":musl_aarch64_libstdcxx")),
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

def musl_runtime_tests():
    native.test_suite(
        name = "musl_shared_link_policy_test",
        tests = ["@llvm//runtimes/musl:shared_link_policy_test"],
    )

    # Test the actual selected argument graph directly: Bazel cannot reliably
    # propagate expected analysis failures through a failed ToolchainInfo.
    for library, test in [("libcxx", _msan_libcxx_rejected_test), ("libstdcxx", _msan_libstdcxx_rejected_test)]:
        test(
            name = "musl_{}_msan_rejected_test".format(library),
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
    ]:
        test(
            name = name,
            target_under_test = "@llvm//toolchain/args:msan_flags",
            target_compatible_with = select({
                "@platforms//os:linux": [],
                "//conditions:default": ["@platforms//:incompatible"],
            }),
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
