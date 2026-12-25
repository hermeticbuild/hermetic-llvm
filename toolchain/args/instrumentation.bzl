"""Compiler and linker flags for LLVM's instrumentation settings."""

load("@rules_cc//cc/toolchains/impl:documented_api.bzl", "cc_args_list")
load("//config:instrumentation.bzl", "INSTRUMENTATION_SETTINGS", "SANITIZERS")

def instrumentation_flag_groups(for_runtime):
    """Declare one conditional group per setting in the calling package."""
    settings = SANITIZERS if for_runtime else INSTRUMENTATION_SETTINGS

    # If neither the target nor the host requests instrumentation, the
    # toolchain can skip all the groups and their per-setting checks.
    native.config_setting(
        name = "no_instrumentation",
        flag_values = {
            Label("//config:" + prefix + setting): "false"
            for setting in settings
            for prefix in ["", "host_"]
        },
    )

    for setting in settings:
        flags = [Label(":%s_compiler_flags" % setting)]

        # Linking a sanitizer runtime while building it would create a cycle.
        if not for_runtime:
            flags.append(Label(":%s_linker_flags" % setting))
            if setting == "fuzzer":
                flags.append(Label(":profile_runtime_windows_linker_flags"))
        cc_args_list(
            name = setting + "_flags",
            args = select({
                Label("//config:%s_enabled" % setting): flags,
                "//conditions:default": [],
            }),
        )

def _enabled_groups(package, settings):
    return select({
        Label(package + ":no_instrumentation"): [],
        "//conditions:default": [Label("%s:%s_flags" % (package, setting)) for setting in settings],
    })

INSTRUMENTATION_ARGS = _enabled_groups("//toolchain/args", INSTRUMENTATION_SETTINGS)
SANITIZER_COMPILE_ARGS = _enabled_groups("//toolchain/runtimes/args", SANITIZERS)
