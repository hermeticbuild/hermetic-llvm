"""Checks sharing through the legacy feature sets consumed by the toolchains."""

_STAGE = str(Label("//toolchain:runtime_stage"))
_LINKMODE = str(Label("//runtimes:linkmode"))
_COMPILE_FLAGS = Label("@rules_cc//cc/toolchains/args/compile_flags:feature")

_variants = transition(
    implementation = lambda _settings, _attr: {
        "runtime": {_STAGE: "stage0", _LINKMODE: "static"},
        "program": {_STAGE: "complete", _LINKMODE: "dynamic"},
    },
    inputs = [],
    outputs = [_STAGE, _LINKMODE],
)

_FlagsInfo = provider("Configured compile flag targets reached by the feature set.", fields = ["targets"])

def _collect_impl(target, ctx):
    return [_FlagsInfo(targets = [target] if target.label == _COMPILE_FLAGS else [
        flag
        for dep in getattr(ctx.rule.attr, "all_of", [])
        for flag in dep[_FlagsInfo].targets
    ])]

_collect = aspect(
    implementation = _collect_impl,
    attr_aspects = ["all_of"],
)

def _test_impl(ctx):
    variants = ctx.split_attr.replacements
    runtime = variants["runtime"][_FlagsInfo].targets
    program = variants["program"][_FlagsInfo].targets
    if len(runtime) != 1 or len(program) != 1:
        fail("Expected one path to the compile flags in each feature set")

    return [AnalysisTestResultInfo(
        success = runtime == program,
        message = "Runtime and program should share the configured compile flags",
    )]

feature_sharing_test = rule(
    implementation = _test_impl,
    analysis_test = True,
    attrs = {
        "replacements": attr.label(mandatory = True, cfg = _variants, aspects = [_collect]),
        "_allowlist_function_transition": attr.label(
            default = "@bazel_tools//tools/allowlists/function_transition_allowlist",
        ),
    },
)
