"""Checks that coverage only instruments targets matching --instrumentation_filter."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")

_COMPILE_FLAGS = {
    "gcc": ["-fprofile-arcs", "-ftest-coverage"],
    "llvm": ["-fprofile-instr-generate", "-fcoverage-mapping"],
}

# Executables and shared libraries that contain the objects of their
# dependencies need the coverage runtime even if they aren't instrumented
# themselves, since their dependencies may be. The shared library of a
# cc_library only contains the library's own objects, so it only needs the
# runtime if the library is instrumented. On Windows, rules_cc also links the
# static-only dependencies of a cc_library into its DLL, so it always needs it.
_LINK_FLAGS = {
    "gcc": ["--coverage"],
    "llvm": ["-fprofile-instr-generate"],
}

def _check_flags(action, flags, expected):
    for flag in flags:
        if (flag in action.argv) != expected:
            fail("%s of %s: expected %s to be %s, got: %s" % (
                action.mnemonic,
                [f.short_path for f in action.outputs.to_list()],
                flag,
                "present" if expected else "absent",
                action.argv,
            ))

def _coverage_instrumentation_test_impl(ctx):
    env = analysistest.begin(ctx)
    compiles = []
    links = []
    for action in analysistest.target_actions(env):
        if action.mnemonic == "CppCompile" and [f for f in action.outputs.to_list() if f.extension == "o"]:
            compiles.append(action)
        elif action.mnemonic == "CppLink":
            links.append(action)

    if not compiles:
        fail("Expected a source compilation")
    if not links:
        fail("Expected a link")
    for action in compiles:
        _check_flags(action, _COMPILE_FLAGS[ctx.attr.format], ctx.attr.instrumented)
    for action in links:
        _check_flags(
            action,
            _LINK_FLAGS[ctx.attr.format],
            ctx.attr.instrumented or not ctx.attr.nodeps_dynamic_library or ctx.attr.windows,
        )
    return analysistest.end(env)

def _coverage_instrumentation_test(format, instrumentation_filter, instrumented, platform = None):
    config_settings = {
        "//command_line_option:collect_code_coverage": True,
        "//command_line_option:experimental_use_llvm_covmap": format == "llvm",
        "//command_line_option:instrumentation_filter": instrumentation_filter,
    }
    if platform:
        config_settings["//command_line_option:platforms"] = platform
    return analysistest.make(
        _coverage_instrumentation_test_impl,
        attrs = {
            "format": attr.string(default = format),
            "instrumented": attr.bool(default = instrumented),
            # Whether the links of the target under test only link its own
            # objects into a shared library, as for a cc_library.
            "nodeps_dynamic_library": attr.bool(),
            # Whether the target under test is built for Windows.
            "windows": attr.bool(default = platform != None),
        },
        config_settings = config_settings,
    )

# Matches the library, which makes the test instrumented as well since it may
# include instrumented headers of its direct dependency.
_INSTRUMENT_LIBRARY = ":coverage_lib$"

# Excludes every target.
_INSTRUMENT_NOTHING = "-.*"

llvm_coverage_instrumented_test = _coverage_instrumentation_test("llvm", _INSTRUMENT_LIBRARY, True)
llvm_coverage_not_instrumented_test = _coverage_instrumentation_test("llvm", _INSTRUMENT_NOTHING, False)
gcc_coverage_instrumented_test = _coverage_instrumentation_test("gcc", _INSTRUMENT_LIBRARY, True)
gcc_coverage_not_instrumented_test = _coverage_instrumentation_test("gcc", _INSTRUMENT_NOTHING, False)

# For targets that aren't instrumented themselves, but link the objects of the
# instrumented library through another dependency.
llvm_coverage_transitively_instrumented_test = _coverage_instrumentation_test("llvm", _INSTRUMENT_LIBRARY, False)
gcc_coverage_transitively_instrumented_test = _coverage_instrumentation_test("gcc", _INSTRUMENT_LIBRARY, False)

# For a cc_library built for MinGW, whose DLL also links its static-only
# dependencies.
_WINDOWS = str(Label("@llvm//platforms:windows_x86_64"))

llvm_coverage_windows_not_instrumented_test = _coverage_instrumentation_test("llvm", _INSTRUMENT_NOTHING, False, _WINDOWS)
gcc_coverage_windows_not_instrumented_test = _coverage_instrumentation_test("gcc", _INSTRUMENT_NOTHING, False, _WINDOWS)
