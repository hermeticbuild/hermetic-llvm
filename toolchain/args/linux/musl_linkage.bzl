"""Dynamic musl's ELF interpreter is a target deployment path, not a build path."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")

def _musl_interpreter_impl(ctx):
    path = ctx.attr._setting[config_common.FeatureFlagInfo].value or ctx.attr.default_interpreter
    if not path.startswith("/") or any([c in path for c in ["\n", "\r", "$"]]):
        fail("musl_dynamic_linker must be an absolute deployment path, not a relative path or $ORIGIN expression: " + repr(path))
    return [BuildSettingInfo(value = path)]

musl_interpreter = rule(
    implementation = _musl_interpreter_impl,
    attrs = {
        "default_interpreter": attr.string(mandatory = True),
        "_setting": attr.label(default = "//config:musl_dynamic_linker_selected_config"),
    },
)
