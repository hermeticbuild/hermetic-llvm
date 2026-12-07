"""Checks that links get each runtime library search directory rpath once."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")
load("@bazel_tools//tools/cpp:toolchain_utils.bzl", "find_cpp_toolchain", "use_cpp_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")

_SEARCH_DIR = "_solib_test"
_RPATHS = [
    "$ORIGIN/" + _SEARCH_DIR,
    "@loader_path/" + _SEARCH_DIR,
]

def _runtime_library_search_directories_test_impl(ctx):
    env = analysistest.begin(ctx)
    cc_toolchain = find_cpp_toolchain(ctx)

    # rules_cc gives cc_test links an $EXEC_ORIGIN rpath when
    # static_link_cpp_runtimes is enabled, which only works at Google, so the
    # toolchain adds the $ORIGIN one. Every other link, and every link when
    # static_link_cpp_runtimes is disabled, already gets the $ORIGIN rpath from
    # rules_cc, so it must not be added twice.
    for static_link_cpp_runtimes in [True, False]:
        feature_configuration = cc_common.configure_features(
            ctx = ctx,
            cc_toolchain = cc_toolchain,
            unsupported_features = [] if static_link_cpp_runtimes else ["static_link_cpp_runtimes"],
        )
        if cc_common.is_enabled(
            feature_configuration = feature_configuration,
            feature_name = "static_link_cpp_runtimes",
        ) != static_link_cpp_runtimes:
            fail("%s: expected static_link_cpp_runtimes to be %s" % (
                ctx.label,
                "enabled" if static_link_cpp_runtimes else "disabled",
            ))
        for is_cc_test in [False, True]:
            variables = cc_common.create_link_variables(
                cc_toolchain = cc_toolchain,
                feature_configuration = feature_configuration,
                runtime_library_search_directories = depset([_SEARCH_DIR]),
                use_test_only_flags = is_cc_test,
            )
            command_line = cc_common.get_memory_inefficient_command_line(
                feature_configuration = feature_configuration,
                action_name = "c++-link-executable",
                variables = variables,
            )
            count = len([arg for arg in command_line if arg in _RPATHS])
            if count != 1:
                fail("%s: expected one %s rpath (static_link_cpp_runtimes=%s, is_cc_test=%s), got %d: %s" % (
                    ctx.label,
                    " or ".join(_RPATHS),
                    static_link_cpp_runtimes,
                    is_cc_test,
                    count,
                    command_line,
                ))
            if static_link_cpp_runtimes and is_cc_test:
                exec_rpath = "$EXEC_ORIGIN/" + _SEARCH_DIR
                count = len([arg for arg in command_line if arg == exec_rpath])
                if count != 1:
                    fail("%s: expected one %s rpath for cc_test with static_link_cpp_runtimes, got %d: %s" % (
                        ctx.label,
                        exec_rpath,
                        count,
                        command_line,
                    ))
    return analysistest.end(env)

runtime_library_search_directories_test = rule(
    implementation = _runtime_library_search_directories_test_impl,
    analysis_test = True,
    fragments = ["cpp"],
    test = True,
    toolchains = use_cpp_toolchain(),
)
