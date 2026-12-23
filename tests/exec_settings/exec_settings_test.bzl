"""Checks that the internal symbolizer's settings don't reach the tools that build it."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")

# Settings that cc_unsanitized_library and cc_internal_symbolizer_object turn off.
_SETTINGS = [
    "//runtimes:cxx_exceptions",
    "//runtimes:cxx_rtti",
    "@llvm-project//llvm:enable_threads",
    "@llvm-project//third-party:llvm_enable_zstd",
]

_disable_settings = transition(
    implementation = lambda settings, attr: {setting: False for setting in _SETTINGS},
    inputs = [],
    outputs = _SETTINGS,
)

def _exec_settings_test_impl(ctx):
    leaked = [
        str(setting.label)
        for setting in ctx.attr._exec_settings
        if not setting[BuildSettingInfo].value
    ]
    return [AnalysisTestResultInfo(
        success = not leaked,
        message = "turned off in the exec configuration: " + ", ".join(leaked),
    )]

exec_settings_test = rule(
    implementation = _exec_settings_test_impl,
    analysis_test = True,
    cfg = _disable_settings,
    attrs = {
        "_exec_settings": attr.label_list(
            cfg = "exec",
            default = _SETTINGS,
        ),
    },
)
