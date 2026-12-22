"""Exercise standalone BOLT training and post-link optimization after FDO."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@llvm//rules/experimental:llvm_bolt_binary.bzl", "llvm_bolt_binary")
load("@llvm//rules/experimental:llvm_bolt_profile.bzl", "llvm_bolt_profile")
load("@llvm//rules/experimental:llvm_fdo_binary.bzl", "llvm_fdo_binary")
load("@llvm//rules/experimental:llvm_workload.bzl", "llvm_workload")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_shell//shell:sh_test.bzl", "sh_test")
load(":failure_test.bzl", "failure_test")

visibility("private")

def bolt_tests(*, compatible):
    if not bazel_features.toolchains.has_use_target_platform_constraints:
        return

    cc_binary(
        name = "bolt_app",
        srcs = ["main.cc"],
        features = ["emit_relocs"],
        deps = ["math"],
        target_compatible_with = compatible,
    )

    # These exercises build llvm-bolt from source on the execution platform.
    llvm_bolt_profile(
        name = "bolt_counts",
        program = "bolt_app",
        workloads = ["one", "two_%m"],
        tags = ["manual"],
    )
    llvm_bolt_binary(
        name = "bolt_release",
        target = "bolt_app",
        profile = "bolt_counts",
        tags = ["manual"],
    )

    # A copied FDO executable must still find its shared libraries during training.
    cc_binary(
        name = "bolt_driver",
        srcs = ["main.cc"],
        dynamic_deps = ["shared"],
        features = ["emit_relocs"],
        deps = ["math"],
        target_compatible_with = compatible,
    )
    llvm_fdo_binary(
        name = "bolt_fdo",
        target = "bolt_driver",
        workloads = ["one"],
        tags = ["manual"],
        target_compatible_with = compatible,
    )
    llvm_bolt_binary(
        name = "bolt_after_fdo",
        target = "bolt_fdo",
        workloads = ["one"],
        tags = ["manual"],
        target_compatible_with = compatible,
    )
    native.filegroup(
        name = "bolt_export",
        srcs = ["bolt_after_fdo"],
        output_group = "bolt_profile",
        tags = ["manual"],
        target_compatible_with = compatible,
    )
    llvm_bolt_binary(
        name = "bolt_reuse",
        target = "bolt_fdo",
        profile = "bolt_export",
        tags = ["manual"],
    )

    cc_binary(
        name = "bolt_process",
        srcs = ["bolt_process.c"],
        features = ["emit_relocs"],
        target_compatible_with = compatible,
    )
    llvm_workload(name = "fork_and_exec")
    llvm_bolt_profile(
        name = "process_counts",
        program = "bolt_process",
        workloads = ["fork_and_exec"],
        tags = ["manual"],
    )

    sh_test(
        name = "bolt_test",
        size = "small",
        srcs = ["bolt_test.sh"],
        args = [
            "$(rootpath :bolt_release)",
            "$(rootpath :bolt_after_fdo)",
            "$(rootpath :bolt_reuse)",
            "$(rootpath :bolt_counts)",
            "$(rootpath :bolt_export)",
            "$(rootpath :process_counts)",
        ],
        data = ["bolt_release", "bolt_after_fdo", "bolt_reuse", "bolt_counts", "bolt_export", "process_counts"],
        tags = ["manual"],
        target_compatible_with = compatible,
    )

    llvm_bolt_binary(
        name = "bolt_wrong_program",
        target = "bolt_fdo",
        profile = "bolt_counts",
        tags = ["manual"],
    )
    failure_test(
        name = "bolt_wrong_program_test",
        message = "trained on a different executable",
        target_under_test = "bolt_wrong_program",
        target_compatible_with = compatible,
    )
