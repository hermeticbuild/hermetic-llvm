"""Verify that archive creation and shared linking consume the same ABI objects."""

load("//3rd_party/gcc:version.bzl", "DEFAULT_GCC_VERSION", "libstdcxx_constraint_value")

def _object_inputs(target):
    return {
        obj: True
        for action in target.actions
        for obj in action.inputs.to_list()
        if obj.extension == "o"
    }

_linux = analysis_test_transition(settings = {
    "//command_line_option:platforms": [
        str(Label("//runtimes/libstdcxx/tests:linux_x86_64_" + libstdcxx_constraint_value(DEFAULT_GCC_VERSION))),
    ],
    # Expose individual archive members as inputs to the shared-link action.
    "//command_line_option:start_end_lib": True,
})

def _shared_abi_objects_test_impl(ctx):
    archive = _object_inputs(ctx.attr.archive[0])
    shared = _object_inputs(ctx.attr.shared[0])
    if not archive:
        return [AnalysisTestResultInfo(success = False, message = "libsupc++.a has no object inputs")]

    for obj in archive:
        if obj not in shared:
            return [AnalysisTestResultInfo(
                success = False,
                message = "libsupc++.a uses %s, but the libstdc++ shared link does not" % obj.path,
            )]
    return [AnalysisTestResultInfo(success = True, message = "")]

shared_abi_objects_test = rule(
    implementation = _shared_abi_objects_test_impl,
    analysis_test = True,
    # The generated test script reports the analysis result without running target code.
    exec_groups = {"test": exec_group()},
    attrs = {
        "archive": attr.label(cfg = _linux, mandatory = True),
        "shared": attr.label(cfg = _linux, mandatory = True),
    },
)
