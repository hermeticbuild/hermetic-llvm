"""Names the shared libc++ after the ABI macros it is built with."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")

def libcxx_shared_library_name(abi_defines):
    """Returns the file name and SONAME of the shared libc++.

    Args:
      abi_defines: the value of `@llvm//config:libcxx_abi_defines`.

    Returns:
      `libc++.so.1` without ABI defines, else a name that depends on the set of
      macros, but not on their order or on repeated entries. The name holds a
      hash of the set, as the macros' own names can exceed the length limit of a
      file name.
    """
    if not abi_defines:
        return "libc++.so.1"
    macros = sorted({define: None for define in abi_defines})
    return "libc++_abi_defines-%x.so.1" % (hash(" ".join(macros)) & 0xffffffff)

_ABI_DEFINES_ATTR = {
    "_abi_defines": attr.label(
        default = "//config:libcxx_abi_defines",
        providers = [BuildSettingInfo],
    ),
}

def _name(ctx):
    return libcxx_shared_library_name(ctx.attr._abi_defines[BuildSettingInfo].value)

def _libcxx_soname_flags_impl(ctx):
    out = ctx.actions.declare_file(ctx.label.name)
    ctx.actions.write(out, "-soname={}\n".format(_name(ctx)))
    return [DefaultInfo(files = depset([out]))]

libcxx_soname_flags = rule(
    doc = """Writes a linker response file that sets the shared libc++'s SONAME.

`cc_shared_library` takes its flags from attributes, which cannot depend on the
value of `@llvm//config:libcxx_abi_defines`.
""",
    implementation = _libcxx_soname_flags_impl,
    attrs = _ABI_DEFINES_ATTR,
)

def _libcxx_named_shared_library_impl(ctx):
    out = ctx.actions.declare_file(_name(ctx))
    ctx.actions.symlink(output = out, target_file = ctx.file.src)
    return [DefaultInfo(
        files = depset([out]),
        runfiles = ctx.runfiles(files = [out]),
    )]

libcxx_named_shared_library = rule(
    doc = """Provides a shared libc++ under the name that matches its SONAME.

Like its flags, a `cc_shared_library`'s file name cannot depend on the value of
`@llvm//config:libcxx_abi_defines`.
""",
    implementation = _libcxx_named_shared_library_impl,
    attrs = {
        "src": attr.label(
            doc = "The shared libc++, linked with `libcxx_soname_flags`.",
            allow_single_file = True,
            mandatory = True,
        ),
    } | _ABI_DEFINES_ATTR,
)
