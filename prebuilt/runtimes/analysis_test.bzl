"""Runtime publication guards use the runtime's mode, not the application's."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("//runtimes/prebuilt:defs.bzl", "runtime_alias")
load("//runtimes/prebuilt:profile.bzl", "runtime_profile")
load(":defs.bzl", "runtime_bundle")
load(":execution_test.bzl", "execution_probe")

def _reject_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "CANNOT PUBLISH SPLIT-DWARF RUNTIMES")
    return analysistest.end(env)

def _accept_impl(ctx):
    env = analysistest.begin(ctx)
    archives = [action for action in analysistest.target_actions(env) if action.mnemonic == "RuntimeArchive"]
    asserts.equals(env, 1, len(archives))
    for action in archives:
        # The Python toolchain interpreter runs the script directly. A
        # py_binary bootstrap would require an undeclared system python3.
        asserts.true(env, action.argv[1].endswith("/package.py"), str(action.argv))
        asserts.true(env, any([file.path == action.argv[0] for file in action.inputs.to_list()]), "Python interpreter must be a declared action input")
    return analysistest.end(env)

def _accept_symbols_impl(ctx):
    env = analysistest.begin(ctx)
    expected = ctx.attr._expected_python[platform_common.ToolchainInfo].py3_runtime.interpreter
    for mnemonic, script in [("RuntimeDebugSymbols", "debug_symbols.py"), ("RuntimeArchive", "package.py")]:
        actions = [action for action in analysistest.target_actions(env) if action.mnemonic == mnemonic]
        asserts.equals(env, 1, len(actions))
        for action in actions:
            asserts.true(env, action.argv[1].endswith("/" + script), str(action.argv))
            asserts.true(env, any([file.path == action.argv[0] for file in action.inputs.to_list()]), "Python interpreter must be a declared action input")
            asserts.equals(env, expected.path, action.argv[0], "Cross-target packaging must execute Python for the execution platform")
    return analysistest.end(env)

def _source_impl(ctx):
    env = analysistest.begin(ctx)
    files = analysistest.target_under_test(env)[DefaultInfo].files.to_list()
    asserts.equals(env, ["package.py"], [file.basename for file in files])
    return analysistest.end(env)

def _strict_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "SPLIT-DWARF RUNTIME DELIVERY IS NOT IMPLEMENTED")
    return analysistest.end(env)

def _execution_tool_impl(ctx):
    env = analysistest.begin(ctx)
    groups = analysistest.target_under_test(env)[OutputGroupInfo]
    asserts.true(env, hasattr(groups, "execution_tool"), "Expose the tool as a top-level verification output")
    if hasattr(groups, "execution_tool"):
        tools = groups.execution_tool.to_list()
        asserts.equals(env, 1, len(tools))
        for tool in tools:
            asserts.true(env, any([tool.path in action.argv for action in analysistest.target_actions(env)]), "The output group must contain the actual executed tool")
    return analysistest.end(env)

_execution_tool_test = analysistest.make(_execution_tool_impl)

_COMMON = {str(Label("//config:runtime_allow_download")): False}

_accept_symbols_test = analysistest.make(
    _accept_symbols_impl,
    # Linux and Intel Mac runs must not execute this target's arm64 Darwin Python.
    config_settings = _COMMON | {"//command_line_option:platforms": [str(Label("//platforms:macos_aarch64"))]},
    attrs = {"_expected_python": attr.label(default = "@rules_python//python:current_py_toolchain", cfg = "exec")},
)

_reject_debug_test = analysistest.make(
    _reject_impl,
    expect_failure = True,
    config_settings = _COMMON | {
        str(Label("//config:runtimes_optimization_mode")): "debug",
        "//command_line_option:compilation_mode": "opt",
        "//command_line_option:fission": ["dbg"],
    },
)

_reject_optimized_test = analysistest.make(
    _reject_impl,
    expect_failure = True,
    config_settings = _COMMON | {
        str(Label("//config:runtimes_optimization_mode")): "optimized",
        "//command_line_option:compilation_mode": "dbg",
        "//command_line_option:fission": ["opt"],
    },
)

_accept_optimized_test = analysistest.make(
    _accept_impl,
    config_settings = _COMMON | {
        str(Label("//config:runtimes_optimization_mode")): "optimized",
        "//command_line_option:compilation_mode": "dbg",
        "//command_line_option:fission": ["dbg"],
    },
)

_accept_debug_test = analysistest.make(
    _accept_impl,
    config_settings = _COMMON | {
        str(Label("//config:runtimes_optimization_mode")): "debug",
        "//command_line_option:compilation_mode": "opt",
        "//command_line_option:fission": ["opt"],
    },
)

_SPLIT_CONSUMER = {
    str(Label("//config:runtime_allow_download")): True,
    str(Label("//config:runtimes_optimization_mode")): "debug",
    "//command_line_option:compilation_mode": "opt",
    "//command_line_option:fission": ["dbg"],
}

_source_fallback_test = analysistest.make(
    _source_impl,
    config_settings = _SPLIT_CONSUMER | {str(Label("//config:runtime_allow_source_fallback")): True},
)

_strict_prebuilt_test = analysistest.make(
    _strict_impl,
    expect_failure = True,
    config_settings = _SPLIT_CONSUMER | {str(Label("//config:runtime_allow_source_fallback")): False},
)

_CC1_PROFILE = Label("//prebuilt/runtimes:publication_cc1_split_profile")
_CC1_SETTINGS = {
    str(Label("//config:runtime_profile")): str(_CC1_PROFILE),
    "//command_line_option:fission": [],
}

_reject_cc1_test = analysistest.make(
    _reject_impl,
    expect_failure = True,
    config_settings = _COMMON | _CC1_SETTINGS,
)

_source_cc1_test = analysistest.make(
    _source_impl,
    config_settings = _CC1_SETTINGS | {
        str(Label("//config:runtime_allow_download")): True,
        str(Label("//config:runtime_allow_source_fallback")): True,
    },
)

_strict_cc1_test = analysistest.make(
    _strict_impl,
    expect_failure = True,
    config_settings = _CC1_SETTINGS | {
        str(Label("//config:runtime_allow_download")): True,
        str(Label("//config:runtime_allow_source_fallback")): False,
    },
)

def publication_test_suite(name):
    """Analyze a fake payload; these tests never build or publish an archive."""
    runtime_profile(
        name = _CC1_PROFILE.name,
        copts = ["-g", "-Xclang", "-split-dwarf-file", "-Xclang", "runtime.dwo", "-Xclang", "-split-dwarf-output", "-Xclang", "runtime.dwo"],
    )
    fixture = name + "_fixture"
    runtime_bundle(
        name = fixture,
        srcs = ["package.py"],
        artifacts = [json.encode({"name": "probe/static", "kind": "static", "path": "lib/probe.a"})],
        component = "probe",
        target_triple = "x86_64-unknown-linux-gnu",
        constraint_values = ["@platforms//os:linux", "@platforms//cpu:x86_64"],
        tags = ["manual"],
    )
    tests = []
    tool_fixture = name + "_execution_fixture"
    execution_probe(name = tool_fixture, tool = ":package", tags = ["manual"])
    tool_test = name + "_execution_tool"
    _execution_tool_test(name = tool_test, target_under_test = ":" + tool_fixture)
    tests.append(":" + tool_test)

    # Analysis only: a fake dylib exercises the separate dSYM producer action
    # without compiling compiler-rt or needing an installed system Python.
    symbols_fixture = name + "_symbols_fixture"
    runtime_bundle(
        name = symbols_fixture,
        srcs = ["package.py"],
        artifacts = [json.encode({"name": "probe/shared", "kind": "shared", "path": "lib/probe.dylib"})],
        component = "probe-darwin",
        target_triple = "aarch64-apple-darwin",
        constraint_values = ["@platforms//os:macos", "@platforms//cpu:aarch64"],
        tags = ["manual"],
    )
    symbols_test = name + "_symbols_python"
    _accept_symbols_test(name = symbols_test, target_under_test = ":" + symbols_fixture)
    tests.append(":" + symbols_test)
    for suffix, test in [
        ("reject_debug", _reject_debug_test),
        ("reject_optimized", _reject_optimized_test),
        ("accept_optimized", _accept_optimized_test),
        ("accept_debug", _accept_debug_test),
        ("reject_cc1", _reject_cc1_test),
    ]:
        test_name = name + "_" + suffix
        test(name = test_name, target_under_test = ":" + fixture)
        tests.append(":" + test_name)
    consumer = name + "_consumer"
    native.filegroup(name = consumer + "_source", srcs = ["package.py"], tags = ["manual"])
    runtime_alias(
        name = consumer,
        actual = ":" + consumer + "_source",
        artifact = "publication-fixture/source",
        tags = ["manual"],
    )
    for suffix, test in [
        ("source_fallback", _source_fallback_test),
        ("strict_prebuilt", _strict_prebuilt_test),
        ("source_cc1", _source_cc1_test),
        ("strict_cc1", _strict_cc1_test),
    ]:
        test_name = name + "_" + suffix
        test(name = test_name, target_under_test = ":" + consumer)
        tests.append(":" + test_name)
    native.test_suite(name = name, tests = tests)
