"""Conditional compiler and linker flags for LLVM instrumentation settings."""

load("//config:defs.bzl", "INSTRUMENTATION_SETTINGS", "SANITIZERS")

def _args(settings, link):
    args = []
    for setting in settings:
        flags = [Label(":%s_compiler_flags" % setting)]
        if link:
            flags.append(Label(":%s_linker_flags" % setting))
            if setting == "fuzzer":
                flags.append(Label(":profile_runtime_windows_linker_flags"))
        args += select({
            Label("//config:%s_enabled" % setting): flags,
            "//conditions:default": [],
        })
    return args

INSTRUMENTATION_ARGS = _args(INSTRUMENTATION_SETTINGS, link = True)

# Linking a sanitizer runtime while building it would create a cycle.
SANITIZER_COMPILE_ARGS = _args(SANITIZERS, link = False)

# Arguments for each public cc_args_list.
INSTRUMENTATION_ARGS_BY_SETTING = {s: _args([s], link = True) for s in INSTRUMENTATION_SETTINGS}
