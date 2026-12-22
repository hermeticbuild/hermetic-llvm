"""Checks native FDO profile arguments and inputs on ThinLTO actions."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")

def _fdo_optimize_test_impl(ctx):
    env = analysistest.begin(ctx)
    compiles = []
    backends = []
    for action in analysistest.target_actions(env):
        if action.mnemonic == "CppCompile":
            compiles.append(action)
        elif action.mnemonic == "CcLtoBackendCompile":
            backends.append(action)

    # Fail during analysis so the Windows build-only checks enforce this too.
    if not compiles:
        fail("Expected a source compilation")
    if not backends:
        fail("Expected a ThinLTO backend compilation")
    for action in compiles + backends:
        profile_args = [arg for arg in action.argv if arg.startswith("-fprofile-use=")]
        expects_profile = action.mnemonic == "CppCompile" or ctx.attr.context_sensitive
        expected_count = 1 if expects_profile else 0
        if len(profile_args) != expected_count:
            fail("%s: expected %d profile arguments, got %s" % (action.mnemonic, expected_count, profile_args))
        if profile_args:
            for flag in ("-Wno-profile-instr-unprofiled", "-Wno-profile-instr-out-of-date"):
                if flag not in action.argv:
                    fail("%s: missing %s" % (action.mnemonic, flag))
            profile_path = profile_args[0].removeprefix("-fprofile-use=")
            if profile_path not in [f.path for f in action.inputs.to_list()]:
                fail("Profile must be an action input: %s" % profile_path)
            if ctx.attr.context_sensitive and not profile_path.endswith("/MergedCS.profdata"):
                fail("Expected the merged ordinary and CS profile, got %s" % profile_path)
    return analysistest.end(env)

def _msvc_fdo_instrument_test_impl(ctx):
    env = analysistest.begin(ctx)
    compiles = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppCompile"]
    links = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    if not compiles or not links:
        fail("Expected CppCompile and CppLink actions")
    for action in compiles:
        for flag in ctx.attr.compile_flags:
            if flag not in action.argv:
                fail("CppCompile missing %s" % flag)
    for action in links:
        if ctx.attr.link_flag not in action.argv:
            fail("CppLink missing %s" % ctx.attr.link_flag)
        for flag in ("-ftemporal-profile", "-Wl,-u,__llvm_profile_runtime", "-Wl,/include:__llvm_profile_runtime"):
            if flag in action.argv:
                fail("CppLink unexpectedly contains %s" % flag)
    return analysistest.end(env)

_FDO_SETTINGS = {
    "//command_line_option:compilation_mode": "opt",
    "//command_line_option:fdo_profile": str(Label("//:fdo_optimize_profile")),
}

_WINDOWS_MSVC_SETTINGS = {
    "//command_line_option:modify_execution_info": [],
    "//command_line_option:platforms": [str(Label("@llvm//platforms:windows_x86_64_msvc"))],
}

fdo_optimize_test = analysistest.make(
    _fdo_optimize_test_impl,
    attrs = {"context_sensitive": attr.bool(default = False)},
    config_settings = _FDO_SETTINGS,
)

cs_fdo_optimize_test = analysistest.make(
    _fdo_optimize_test_impl,
    attrs = {"context_sensitive": attr.bool(default = True)},
    config_settings = dict(_FDO_SETTINGS, **{
        "//command_line_option:cs_fdo_profile": str(Label("//:cs_fdo_optimize_profile")),
    }),
)

windows_msvc_cs_fdo_optimize_test = analysistest.make(
    _fdo_optimize_test_impl,
    attrs = {"context_sensitive": attr.bool(default = True)},
    config_settings = dict(_FDO_SETTINGS, **(_WINDOWS_MSVC_SETTINGS | {
        "//command_line_option:cs_fdo_profile": str(Label("//:cs_fdo_optimize_profile")),
    })),
)

windows_msvc_fdo_instrument_temporal_test = analysistest.make(
    _msvc_fdo_instrument_test_impl,
    attrs = {
        "compile_flags": attr.string_list(default = ["-fprofile-generate=fdo_out", "-ftemporal-profile"]),
        "link_flag": attr.string(default = "-fprofile-generate=fdo_out"),
    },
    config_settings = dict(_WINDOWS_MSVC_SETTINGS, **{
        "//command_line_option:fdo_instrument": "fdo_out",
        str(Label("@llvm//config:fdo_instrumentation")): "ir_temporal",
    }),
)

windows_msvc_fdo_instrument_frontend_test = analysistest.make(
    _msvc_fdo_instrument_test_impl,
    attrs = {
        "compile_flags": attr.string_list(default = ["-fprofile-instr-generate=fdo_out/default_%m.profraw"]),
        "link_flag": attr.string(default = "-fprofile-instr-generate=fdo_out/default_%m.profraw"),
    },
    config_settings = dict(_WINDOWS_MSVC_SETTINGS, **{
        "//command_line_option:fdo_instrument": "fdo_out",
        str(Label("@llvm//config:fdo_instrumentation")): "frontend",
    }),
)
