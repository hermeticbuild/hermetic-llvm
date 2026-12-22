"""Verify that archive creation and shared linking consume the same ABI objects."""

load("//3rd_party/gcc:version.bzl", "DEFAULT_GCC_VERSION", "libstdcxx_constraint_value")

_ObjectInputsInfo = provider("Object files consumed by a target's actions.", fields = ["objects"])

def _object_inputs_impl(target, _ctx):
    objects = {f: True for a in target.actions for f in a.inputs.to_list() if f.extension == "o"}
    return [_ObjectInputsInfo(objects = objects)]

_object_inputs = aspect(implementation = _object_inputs_impl)

_linux = analysis_test_transition(settings = {
    "//command_line_option:platforms": [
        str(Label("//runtimes/libstdcxx/tests:linux_x86_64_" + libstdcxx_constraint_value(DEFAULT_GCC_VERSION))),
    ],
    # Expose individual archive members as inputs to the shared-link action.
    "//command_line_option:start_end_lib": True,
})

def _shared_abi_objects_test_impl(ctx):
    archive = ctx.attr.archive[0][_ObjectInputsInfo].objects
    shared = ctx.attr.shared[0][_ObjectInputsInfo].objects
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
    attrs = {
        "archive": attr.label(cfg = _linux, aspects = [_object_inputs], mandatory = True),
        "shared": attr.label(cfg = _linux, aspects = [_object_inputs], mandatory = True),
    },
)
