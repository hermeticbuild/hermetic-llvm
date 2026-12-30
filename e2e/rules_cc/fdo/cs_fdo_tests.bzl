"""Exercise both wrappers through the public profile output groups."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@llvm//rules/experimental:llvm_fdo_binary.bzl", "llvm_fdo_binary")
load("@llvm//rules/experimental:llvm_fdo_profile.bzl", "llvm_fdo_profile")
load("@llvm//rules/experimental:llvm_fdo_shared_library.bzl", "llvm_fdo_shared_library")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_shell//shell:sh_test.bzl", "sh_test")
load("@with_cfg.bzl", "with_cfg")

visibility("private")

opt_sh_test, _opt_sh_test_internal = with_cfg(sh_test).set("compilation_mode", "opt").build()

temporal_sh_test, _temporal_sh_test_internal = with_cfg(sh_test).set(
    Label("@llvm//config:fdo_instrumentation"),
    "ir_temporal",
).build()

def cs_fdo_tests(*, compatible, shared_compatible):
    # Bazel 8 cannot run the native CS profile merger with this toolchain.
    if not bazel_features.cc.supports_starlarkified_toolchains:
        return

    llvm_fdo_binary(
        name = "cs_app",
        target = "app",
        context_sensitive = True,
        workloads = ["one", "two_%m"],
        target_compatible_with = compatible,
    )
    llvm_fdo_shared_library(
        tags = ["manual"],
        name = "cs_shared",
        target = "shared",
        driver = "driver",
        context_sensitive = True,
        workloads = ["one", "two_%m"],
        target_compatible_with = shared_compatible,
    )
    llvm_fdo_binary(
        name = "cs_app_reused",
        target = "app",
        profile = "cs_app_fdo_profile",
        cs_profile = "cs_app_cs_fdo_profile",
        target_compatible_with = compatible,
    )
    llvm_fdo_shared_library(
        tags = ["manual"],
        name = "cs_shared_reused",
        target = "shared",
        profile = "cs_shared_fdo_profile",
        cs_profile = "cs_shared_cs_fdo_profile",
        target_compatible_with = shared_compatible,
    )

    # One temporal profile supplies both the startup order and the base IR counts.
    llvm_fdo_profile(
        name = "inlined_profile",
        program = "app",
        base_profile = "startup_profile",
        workloads = ["one", "two_%m"],
        target_compatible_with = compatible,
    )
    llvm_fdo_binary(
        name = "cs_from_profiles",
        target = "startup",
        profile = "startup_profile",
        cs_profile = "inlined_profile",
        target_compatible_with = compatible,
    )

    for suffix in ["", "_reused"]:
        cc_binary(
            name = "cs_consumer" + suffix,
            testonly = True,
            srcs = ["main.cc"],
            deps = ["math"],
            dynamic_deps = ["cs_shared" + suffix],
            tags = ["manual"],
            target_compatible_with = shared_compatible,
        )

    for target, executable, constraints, test in [
        ("cs_app", "cs_app", compatible, sh_test),
        ("cs_app_reused", "cs_app_reused", compatible, sh_test),
        # Reusing a profile pair must work with a non-default instrumentation mode.
        ("cs_from_profiles", "cs_from_profiles", compatible, temporal_sh_test),
        ("cs_shared", "cs_consumer", shared_compatible, opt_sh_test),
        ("cs_shared_reused", "cs_consumer_reused", shared_compatible, opt_sh_test),
    ]:
        inputs = [executable, "@llvm//tools:llvm-profdata"]
        for group in ["fdo_profile", "cs_fdo_profile"]:
            name = target + "_" + group
            native.filegroup(
                name = name,
                srcs = [target],
                output_group = group,
                tags = ["manual"],
                target_compatible_with = constraints,
            )
            inputs.append(name)

        test(
            name = target + "_test",
            size = "small",
            srcs = ["workloads_test.sh"],
            args = ["$(rootpath %s)" % label for label in inputs],
            data = inputs,
            target_compatible_with = constraints,
        )
