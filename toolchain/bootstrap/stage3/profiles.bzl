"""Training workloads for the internal LLVM prebuilt."""

load("@rules_shell//shell:sh_test.bzl", "sh_test")
load("//:defs.bzl", "exec_test")
load("//toolchain/bootstrap:collect_compiler_profiles.bzl", "collect_compiler_profiles")
load("//toolchain/bootstrap:fdo_profile.bzl", "llvm_fdo_profile_data")
load("//toolchain/bootstrap:transition_settings.bzl", "TRAINING_CPUS")

def declare_compiler_profiles(*, workloads, test_workload):
    # The rules_cc patch only applies to the root module.
    if native.repo_name() != "":
        return

    for cpu in TRAINING_CPUS:
        profiles = []
        for project, (binary, platforms) in workloads.items():
            for platform in platforms:
                name = "train_%s_linux_%s_to_%s" % (project, cpu, platform)
                collect_compiler_profiles(
                    name = name,
                    binary = binary,
                    compiler_cpu = cpu,
                    execution_platform = "@rbe_platform//:rbe_linux_%s_musl" % cpu,
                    target_platform = "//platforms:" + platform,
                )
                profiles.append(name)

        llvm_fdo_profile_data(
            name = "llvm_fdo_profdata_linux_" + cpu,
            profiles = profiles,
            visibility = ["//visibility:public"],
        )

    native.alias(
        name = "llvm_fdo_profdata",
        actual = select({
            "@platforms//cpu:" + cpu: "llvm_fdo_profdata_linux_" + cpu
            for cpu in TRAINING_CPUS
        }),
        visibility = ["//visibility:public"],
    )

    # Exercise the release merger with just one ELF workload.
    llvm_fdo_profile_data(
        name = "test_profile",
        testonly = True,
        profiles = [test_workload],
        tags = ["manual"],
    )

    exec_test(
        name = "fdo_profile_test",
        srcs = ["fdo_profile_test.sh"],
        args = [
            "$(rootpath //toolchain/bootstrap/stage1:llvm-profdata)",
            "$(rootpath test_profile)",
        ],
        data = ["test_profile"],
        rule = sh_test,
        tags = ["manual"],
        tools = ["//toolchain/bootstrap/stage1:llvm-profdata"],
    )
