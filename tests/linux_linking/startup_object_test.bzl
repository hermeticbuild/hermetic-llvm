"""Check that different consumers get the same startup object artifact."""

load("@with_cfg.bzl", "with_cfg")
load("//toolchain/runtimes:with_cfg_runtimes_common.bzl", "configure_builder_for_runtimes")

_files = with_cfg(native.filegroup)
static_inputs, _static_inputs = configure_builder_for_runtimes(_files.clone(), "stage0").build()
shared_inputs, _shared_inputs = configure_builder_for_runtimes(_files.clone(), "stage1", linkmode = "dynamic").build()

def _same_object_test_impl(ctx):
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
        "object": attr.label(allow_single_file = [".o"], mandatory = True),
        "via": attr.label_list(allow_empty = False),
    },
)
