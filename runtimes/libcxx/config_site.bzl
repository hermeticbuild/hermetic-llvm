"""Generates libc++'s `__config_site` header."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")

_ABI_DEFINE_PREFIX = "_LIBCPP_ABI_"
_IDENTIFIER_CHARACTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"

def _abi_define_lines(abi_defines):
    # Mirrors libcxx/CMakeLists.txt, which rejects a LIBCXX_ABI_DEFINES
    # entry that does not start with _LIBCPP_ABI_ and writes one
    # "#define <entry>" line for each. An entry here must also be a bare
    # macro name: the options are defined without a value.
    lines = []
    for define in abi_defines:
        if not define.startswith(_ABI_DEFINE_PREFIX) or define == _ABI_DEFINE_PREFIX:
            fail("Invalid ABI macro {} in @llvm//config:libcxx_abi_defines: expected a name of the form {}<option>".format(
                repr(define),
                _ABI_DEFINE_PREFIX,
            ))
        for character in define.elems():
            if character not in _IDENTIFIER_CHARACTERS:
                fail("Invalid ABI macro {} in @llvm//config:libcxx_abi_defines: expected a macro name".format(repr(define)))
        lines.append("#define " + define)
    return lines

def _libcxx_config_site_impl(ctx):
    lines = (
        ctx.attr.content +
        _abi_define_lines(ctx.attr._abi_defines[BuildSettingInfo].value) +
        ctx.attr.footer
    )

    # Line endings as skylib's write_file chooses them by default.
    windows = ctx.attr._windows_constraint[platform_common.ConstraintValueInfo]
    newline = "\r\n" if ctx.target_platform_has_constraint(windows) else "\n"
    ctx.actions.write(
        output = ctx.outputs.out,
        content = newline.join(lines),
    )
    return [DefaultInfo(
        files = depset([ctx.outputs.out]),
        data_runfiles = ctx.runfiles(files = [ctx.outputs.out]),
    )]

libcxx_config_site = rule(
    doc = """Writes libc++'s `__config_site`.

The header is `content`, then one `#define` for each macro in
`@llvm//config:libcxx_abi_defines`, then `footer`. With no ABI defines, it is
`content` followed by `footer`.
""",
    implementation = _libcxx_config_site_impl,
    attrs = {
        "content": attr.string_list(
            doc = "Lines before the ABI defines.",
            mandatory = True,
        ),
        "footer": attr.string_list(
            doc = "Lines after the ABI defines.",
            mandatory = True,
        ),
        "out": attr.output(
            doc = "The header to write.",
            mandatory = True,
        ),
        "_abi_defines": attr.label(
            default = "//config:libcxx_abi_defines",
            providers = [BuildSettingInfo],
        ),
        "_windows_constraint": attr.label(
            default = "@platforms//os:windows",
            providers = [platform_common.ConstraintValueInfo],
        ),
    },
)
