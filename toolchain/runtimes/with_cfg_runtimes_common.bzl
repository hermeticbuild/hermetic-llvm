load("//config:defs.bzl", "INSTRUMENTATION_SETTINGS")
load(":fdo.bzl", "FDO_OPTIONS")

# Inherit only the sanitizer settings supported by the C++ standard library
# runtimes. The caller still decides whether to enable any of them.
CXX_STDLIB_INHERITED_SANITIZERS = ["asan", "msan"]

# Settings that split the configuration of the targets reaching a runtime but
# must not change the runtime itself. Fixing them builds each runtime once
# instead of once per value. Runtimes are never instrumented for coverage.
RUNTIME_RESET_SETTINGS = {
    "collect_code_coverage": False,
    "instrument_test_targets": False,
    "instrumentation_filter": "-/javatests[/:],-/test/java[/:]",
    # The runtimes never read Xcode, so they keep the Bazel default.
    "xcode_version_config": Label("@bazel_tools//tools/cpp:host_xcodes"),
}

def runtime_reset_transition_settings():
    """Returns RUNTIME_RESET_SETTINGS keyed by transition setting names."""
    return {
        "//command_line_option:" + setting: value
        for setting, value in RUNTIME_RESET_SETTINGS.items()
    }

# Release policy is expressed through compiler-personality features rather
# than user compile options. Reset it at the same runtime boundary as the
# user options: each runtime owns its exception, RTTI, and frame-pointer
# requirements independently from the final LLVM product. The coverage
# features are off because runtimes are never instrumented, and every runtime
# stage links the empty @llvm//runtimes:none whether or not
# static_link_cpp_runtimes is on, so consumers that toggle these features
# still share each runtime. Listed in the order Bazel normalizes features to.
RUNTIME_RESET_FEATURES = [
    "-coverage",
    "-gcc_coverage_map_format",
    "-llvm_coverage_map_format",
    "-no_exceptions",
    "-no_rtti",
    "-omit_frame_pointer",
    "-static_link_cpp_runtimes",
]

def configure_builder_for_runtimes(builder, runtime_stage, linkmode = "static", inherit_sanitizers = []):
    # The problem is that compiler-rt and start libs can only be compiled with
    # a specific set of flags and compilation mode. It is not safe to let the user
    # interfere with them using default command line flags.
    # TODO: Expose a build setting to extend those flags.
    builder.set("copt", [])
    builder.set("cxxopt", [])
    builder.set("conlyopt", [])
    builder.set("linkopt", [])
    builder.set("host_copt", [])
    builder.set("host_cxxopt", [])
    builder.set("host_conlyopt", [])
    builder.set("host_linkopt", [])

    for option in FDO_OPTIONS:
        builder.set(option, None)

    builder.extend("features", RUNTIME_RESET_FEATURES)

    # Even when reached from the private symbolizer, ordinary runtimes
    # are built with exception and RTTI support.
    builder.set(Label("//runtimes:cxx_exceptions"), True)
    builder.set(Label("//runtimes:cxx_rtti"), True)

    for setting, value in RUNTIME_RESET_SETTINGS.items():
        builder.set(setting, value)

    # We are compiling runtimes without any kind of other dependencies.
    builder.set(
        Label("//toolchain:runtime_stage"),
        runtime_stage,
    )

    builder.set(
        Label("//runtimes:linkmode"),
        linkmode,
    )

    for sanitizer in inherit_sanitizers:
        if sanitizer not in INSTRUMENTATION_SETTINGS:
            fail("Unknown sanitizer to inherit: " + sanitizer)

    for setting in INSTRUMENTATION_SETTINGS:
        if setting not in inherit_sanitizers:
            builder.set(Label("//config:" + setting), False)
            builder.set(Label("//config:host_" + setting), False)

    return builder
