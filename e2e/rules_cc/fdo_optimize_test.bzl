"""Checks native FDO profile arguments and inputs on ThinLTO actions."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")

def _is_raw_assembly(action):
    return any([f.basename.endswith((".s", ".asm")) for f in action.inputs.to_list()])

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
        is_asm = action.mnemonic == "CppCompile" and _is_raw_assembly(action)
        expects_profile = (not is_asm) and (action.mnemonic == "CppCompile" or ctx.attr.context_sensitive)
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
    actions = analysistest.target_actions(env)
    compiles = [a for a in actions if a.mnemonic == "CppCompile"]
    asm_compiles = [a for a in compiles if _is_raw_assembly(a)]
    src_compiles = [a for a in compiles if not _is_raw_assembly(a)]
    links = [a for a in actions if a.mnemonic in ("CppLink", "CppLTOIndexing")]
    if not src_compiles or not asm_compiles or not links:
        fail("Expected CppCompile, raw assembly, and link actions")
    for action in src_compiles:
        for flag in ctx.attr.compile_flags:
            if flag not in action.argv:
                fail("CppCompile missing %s" % flag)
    for action in asm_compiles:
        for arg in action.argv:
            if arg.startswith(("-fprofile-", "-fcs-profile-", "-ftemporal-profile")):
                fail("Raw assembly unexpectedly received %s" % arg)
    for action in links:
        for flag in ctx.attr.link_flags:
            if flag not in action.argv:
                fail("%s missing %s" % (action.mnemonic, flag))
        for flag in ("-ftemporal-profile", "-Wl,-u,__llvm_profile_runtime", "-Wl,/include:__llvm_profile_runtime"):
            if flag in action.argv:
                fail("%s unexpectedly contains %s" % (action.mnemonic, flag))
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
        "link_flags": attr.string_list(default = ["-fprofile-generate=fdo_out"]),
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
        "link_flags": attr.string_list(default = ["-fprofile-instr-generate=fdo_out/default_%m.profraw"]),
    },
    config_settings = dict(_WINDOWS_MSVC_SETTINGS, **{
        "//command_line_option:fdo_instrument": "fdo_out",
        str(Label("@llvm//config:fdo_instrumentation")): "frontend",
    }),
)

def _msvc_fdo_dll_binary_test_impl(ctx):
    env = analysistest.begin(ctx)
    target = analysistest.target_under_test(env)
    exe = target[DefaultInfo].files_to_run.executable
    for label, runfiles in (
        ("default_runfiles", target[DefaultInfo].default_runfiles),
        ("data_runfiles", target[DefaultInfo].data_runfiles),
    ):
        adjacent = {
            f.basename: True
            for f in runfiles.files.to_list()
            if f.dirname == exe.dirname
        }
        for dll in ctx.attr.expected_dlls:
            if dll not in adjacent:
                fail("%s missing sibling %s next to %s (found %s)" % (label, dll, exe.path, sorted(adjacent)))
    return analysistest.end(env)

windows_msvc_fdo_dll_binary_test = analysistest.make(
    _msvc_fdo_dll_binary_test_impl,
    attrs = {"expected_dlls": attr.string_list(mandatory = True)},
    config_settings = _WINDOWS_MSVC_SETTINGS,
)

windows_msvc_cs_fdo_instrument_test = analysistest.make(
    _msvc_fdo_instrument_test_impl,
    attrs = {
        "compile_flags": attr.string_list(default = ["-fcs-profile-generate=cs_fdo_out"]),
        "link_flags": attr.string_list(default = [
            "-fcs-profile-generate=cs_fdo_out",
            "/clang:-Xlinker",
            "/clang:/include:__llvm_profile_filename",
        ]),
    },
    config_settings = dict(_WINDOWS_MSVC_SETTINGS, **{
        "//command_line_option:compilation_mode": "opt",
        "//command_line_option:cs_fdo_instrument": "cs_fdo_out",
    }),
)
