"""Expose the installed linker path and its digest to the same link action."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")

def _apple_linker_impl(ctx):
    if ctx.attr.error:
        fail(ctx.attr.error)
    return [
        DefaultInfo(files = depset([ctx.file.stamp])),
        BuildSettingInfo(value = ctx.attr.path),
    ]

apple_linker = rule(
    implementation = _apple_linker_impl,
    attrs = {
        "error": attr.string(),
        "path": attr.string(),
        "stamp": attr.label(allow_single_file = True),
    },
)
