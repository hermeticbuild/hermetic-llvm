"""Check that startup objects share a configuration with stage-0 archives."""

load("@with_cfg.bzl", "with_cfg")
load("//toolchain/runtimes:with_cfg_runtimes_common.bzl", "configure_builder_for_runtimes")

_files = with_cfg(native.filegroup)
static_inputs, _static_inputs = configure_builder_for_runtimes(_files.clone(), "stage0").build()
shared_inputs, _shared_inputs = configure_builder_for_runtimes(_files.clone(), "stage1", linkmode = "dynamic").build()

def _same_object_test_impl(ctx):
    # The archive uses its own transition to build the same crtbegin library.
    # This catches a wrong configuration even if all object consumers agree.
    if ctx.file.object.root != ctx.file.archive.root:
        return [AnalysisTestResultInfo(
            success = False,
            message = "%s and %s should be in the same stage-0 output root" % (
                ctx.file.object.path,
                ctx.file.archive.path,
            ),
        )]

    for dep in ctx.attr.via:
        files = dep[DefaultInfo].files.to_list()
        if files != [ctx.file.object]:
            return [AnalysisTestResultInfo(
                success = False,
                message = "%s returned %s, expected [%s]" % (
                    dep.label,
                    [f.path for f in files],
                    ctx.file.object.path,
                ),
            )]
    return [AnalysisTestResultInfo(success = True, message = "")]

same_object_test = rule(
    implementation = _same_object_test_impl,
    analysis_test = True,
    attrs = {
        "archive": attr.label(allow_single_file = [".a"], mandatory = True),
        "object": attr.label(allow_single_file = [".o"], mandatory = True),
        "via": attr.label_list(allow_empty = False),
    },
    # The result script can run on the host even when the CRT is cross-compiled.
    exec_groups = {"test": exec_group()},
)
