"""Packages Cosmopolitan ELF executables as an Actually Portable Executable."""

def _apify_binary_impl(ctx):
    apelink = ctx.file._apelink
    args = ctx.actions.args()
    args.add(apelink)
    args.add("-o", ctx.outputs.out)

    inputs = []
    runfiles = []
    if ctx.file.x86_64:
        args.add("-l", ctx.file.x86_64_loader)
        inputs.extend([ctx.file.x86_64_loader, ctx.file.x86_64])
        runfiles.append(ctx.attr.x86_64[DefaultInfo].default_runfiles)
    if ctx.file.aarch64:
        args.add("-l", ctx.file.aarch64_loader)
        args.add("-M", ctx.file._ape_m1_source)
        inputs.extend([ctx.file.aarch64_loader, ctx.file._ape_m1_source, ctx.file.aarch64])
        runfiles.append(ctx.attr.aarch64[DefaultInfo].default_runfiles)
    if not inputs:
        fail("Set x86_64, aarch64, or both")

    args.add_all([elf for elf in [ctx.file.x86_64, ctx.file.aarch64] if elf])
    ctx.actions.run(
        executable = ctx.file._loader,
        arguments = [args],
        tools = [apelink],
        inputs = inputs,
        outputs = [ctx.outputs.out],
        mnemonic = "Apelink",
    )
    providers = [DefaultInfo(
        executable = ctx.outputs.out,
        runfiles = ctx.runfiles().merge_all(runfiles),
    )]

    # An AArch64-only APE has no PE header.
    if ctx.file.x86_64:
        check = ctx.actions.declare_file(ctx.label.name + ".pecheck")
        ctx.actions.run_shell(
            command = 'exec "$1" "$2" "$3" > "$4"',
            arguments = [ctx.file._loader.path, ctx.file._pecheck.path, ctx.outputs.out.path, check.path],
            tools = [ctx.file._loader, ctx.file._pecheck],
            inputs = [ctx.outputs.out],
            outputs = [check],
            mnemonic = "Pecheck",
        )
        providers.append(OutputGroupInfo(_validation = depset([check])))
    return providers

_apify_binary = rule(
    implementation = _apify_binary_impl,
    executable = True,
    attrs = {
        "aarch64": attr.label(allow_single_file = True),
        "out": attr.output(mandatory = True),
        "x86_64": attr.label(allow_single_file = True),
        "aarch64_loader": attr.label(default = "@cosmopolitan_sdk//:bin/ape-arm64.elf", allow_single_file = True),
        "x86_64_loader": attr.label(default = "@cosmopolitan_sdk//:bin/ape-x86_64.elf", allow_single_file = True),
        "_ape_m1_source": attr.label(default = "@cosmopolitan_source//:ape/ape-m1.c", allow_single_file = [".c"]),
        "_apelink": attr.label(default = "//prebuilt/cosmo:exec_apelink", allow_single_file = True, cfg = "exec"),
        "_loader": attr.label(default = "//runtimes/cosmo:ape_loader", allow_single_file = True, cfg = "exec"),
        "_pecheck": attr.label(default = "//prebuilt/cosmo:exec_pecheck", allow_single_file = True, cfg = "exec"),
    },
)

def apify_binary(
        name,
        *,
        x86_64 = None,
        aarch64 = None,
        x86_64_loader = None,
        aarch64_loader = None,
        **kwargs):
    """Packages Cosmopolitan ELF files with apelink.

    Args:
        name: Rule name. The output is named <name>.com.
        x86_64: Optional Cosmopolitan x86-64 ELF target.
        aarch64: Optional Cosmopolitan AArch64 ELF target.
        x86_64_loader: ELF loader to embed for x86-64.
        aarch64_loader: ELF loader to embed for AArch64.
        **kwargs: Common Bazel rule attributes.
    """
    _apify_binary(
        name = name,
        x86_64 = x86_64,
        aarch64 = aarch64,
        x86_64_loader = x86_64_loader,
        aarch64_loader = aarch64_loader,
        out = name + ".com",
        **kwargs
    )
