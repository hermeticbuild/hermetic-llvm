load("@bazel_skylib//lib:selects.bzl", "selects")
load("//constraints/libc:libc_versions.bzl", "GLIBCS", "LIBCS")
load("//constraints/wasi:variants.bzl", "WASI_TARGET_TRIPLES")
load("//constraints/windows/abi:abis.bzl", "WINDOWS_ABIS", "WINDOWS_MINGW_COMPATIBLE_ABIS")
load("//platforms:common.bzl", "LIBC_SUPPORTED_TARGETS", "SUPPORTED_TARGETS", "WINDOWS_TARGETS")
load("//toolchain:bootstrap_stages.bzl", "BOOTSTRAP_STAGES")

def declare_config_settings():
    for (target_os, target_cpu) in SUPPORTED_TARGETS:
        native.config_setting(
            name = "{}_{}".format(target_os, target_cpu),
            constraint_values = [
                "@platforms//cpu:" + target_cpu,
                "@platforms//os:" + target_os,
            ],
            visibility = ["//visibility:public"],
        )

        for bootstrap_stage in BOOTSTRAP_STAGES:
            native.config_setting(
                name = "%s_%s_%s" % (target_os, target_cpu, bootstrap_stage),
                constraint_values = [
                    "@platforms//cpu:" + target_cpu,
                    "@platforms//os:" + target_os,
                ],
                flag_values = {
                    "//toolchain:bootstrap_stage": bootstrap_stage,
                },
                visibility = ["//visibility:public"],
            )

    declare_config_settings_libc_aware()
    declare_config_settings_windows_abi_aware()
    declare_config_settings_wasi()

def declare_config_settings_wasi():
    for variant in WASI_TARGET_TRIPLES:
        native.config_setting(
            name = "wasi_wasm32_" + variant,
            constraint_values = [
                "@platforms//cpu:wasm32",
                "@platforms//os:wasi",
                "//constraints/wasi:" + variant,
            ],
            visibility = ["//visibility:public"],
        )

    selects.config_setting_group(
        name = "wasi_components",
        match_any = [
            ":wasi_wasm32_p2",
            ":wasi_wasm32_p3",
        ],
        visibility = ["//visibility:public"],
    )

def declare_config_settings_libc_aware():
    for (target_os, target_cpu) in LIBC_SUPPORTED_TARGETS:
        for libc in LIBCS + ["unconstrained"]:
            native.config_setting(
                name = "{}_{}_{}".format(target_os, target_cpu, libc),
                constraint_values = [
                    "@platforms//cpu:{}".format(target_cpu),
                    "@platforms//os:{}".format(target_os),
                    "//constraints/libc:{}".format(libc),
                ],
                visibility = ["//visibility:public"],
            )

        selects.config_setting_group(
            name = "{}_{}_gnu".format(target_os, target_cpu),
            match_all = [
                "@platforms//cpu:{}".format(target_cpu),
                "@platforms//os:{}".format(target_os),
                ":gnu",
            ],
            visibility = ["//visibility:public"],
        )

    _declare_gnu()

    native.config_setting(
        name = "musl",
        constraint_values = [
            "//constraints/libc:musl",
        ],
        visibility = ["//visibility:public"],
    )

def _declare_gnu():
    glibcs = ["//constraints/libc:{}".format(libc) for libc in GLIBCS]
    unconstrained = [
        ":{}_{}_unconstrained".format(target_os, target_cpu)
        for (target_os, target_cpu) in LIBC_SUPPORTED_TARGETS
    ]

    # External callers can alias more than one version to the same libc.
    # Preserve the first match for these caller-owned constraints.
    if native.package_relative_label(glibcs[0]) != Label(glibcs[0]):
        selects.config_setting_group(
            name = "gnu",
            match_any = glibcs + unconstrained,
            visibility = ["//visibility:public"],
        )
        return

    # LLVM defines a distinct constraint value for each version.
    native.alias(
        name = "gnu",
        actual = select({libc: libc for libc in glibcs} | {
            "//conditions:default": ":_gnu_unconstrained",
        }),
        visibility = ["//visibility:public"],
    )

    # Each condition requires a different CPU. Using the last as the default
    # preserves the resolved label even when none of the conditions match.
    native.alias(
        name = "_gnu_unconstrained",
        actual = select({condition: condition for condition in unconstrained[:-1]} | {
            "//conditions:default": unconstrained[-1],
        }),
        visibility = ["//visibility:private"],
    )

def declare_config_settings_windows_abi_aware():
    for target_os, target_cpu in WINDOWS_TARGETS:
        for abi in WINDOWS_ABIS:
            native.config_setting(
                name = "{}_{}_{}".format(target_os, target_cpu, abi),
                constraint_values = [
                    "@platforms//cpu:" + target_cpu,
                    "@platforms//os:" + target_os,
                    "//constraints/windows/abi:" + abi,
                ],
                visibility = ["//visibility:public"],
            )

        selects.config_setting_group(
            name = "{}_{}_mingw_compatible".format(target_os, target_cpu),
            match_any = [
                "{}_{}_{}".format(target_os, target_cpu, abi)
                for abi in WINDOWS_MINGW_COMPATIBLE_ABIS
            ],
            visibility = ["//visibility:public"],
        )
