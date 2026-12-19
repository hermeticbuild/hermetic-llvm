"""Builds Cosmopolitan's CRT objects and linker scripts with Clang."""

def _startup_file_impl(ctx):
    linker_script = ctx.file.src.extension == "lds"
    args = ctx.actions.args()
    args.add("--target=" + ctx.attr.triple)
    args.add_all(["-nostdinc", "-D_COSMO_SOURCE", "-iquote", ctx.label.workspace_root or "."])
    args.add("-include", ctx.file.normalize)
    if linker_script:
        args.add_all(["-E", "-P", "-x", "c", "-D__LINKER__"])
    else:
        args.add_all(["-c", "-Wa,--noexecstack"])
    args.add("-o", ctx.outputs.out)
    args.add(ctx.file.src)
    ctx.actions.run(
        executable = ctx.attr.clang[DefaultInfo].files_to_run,
        arguments = [args],
        inputs = [ctx.file.src, ctx.file.normalize] + ctx.files.headers,
        outputs = [ctx.outputs.out],
        mnemonic = "CosmopolitanLinkerScript" if linker_script else "CosmopolitanStartupObject",
    )

_startup_file = rule(
    implementation = _startup_file_impl,
    attrs = {
        "clang": attr.label(allow_single_file = True, executable = True, cfg = "exec", mandatory = True),
        "headers": attr.label(allow_files = True, mandatory = True),
        "normalize": attr.label(allow_single_file = [".inc"], mandatory = True),
        "out": attr.output(mandatory = True),
        "src": attr.label(allow_single_file = [".S", ".lds"], mandatory = True),
        "triple": attr.string(mandatory = True),
    },
)

def cosmo_stage1_tool(name, command):
    """Selects the source-built tool for the execution platform."""
    native.alias(
        name = name,
        actual = select({
            "@llvm//platforms/config:" + platform: "@llvm//toolchain/bootstrap:stage1_" + platform + "/bin/" + command
            for platform in ["linux_aarch64", "linux_x86_64", "macos_aarch64", "macos_x86_64"]
        }),
        visibility = ["//visibility:private"],
    )

def cosmo_startup_files(headers):
    """Adds CRT objects, the x86-64 APE object, and both linker scripts.

    Args:
        headers: Filegroup containing Cosmopolitan's source headers.
    """

    # Only the x86-64 linker consumes the APE object from ape/ape.S.
    for cpu, name, src, out in [
        ("aarch64", "crt", "libc/crt/crt.S", "crt.o"),
        ("aarch64", "script", "ape/aarch64.lds", "aarch64.lds"),
        ("x86_64", "crt", "libc/crt/crt.S", "crt.o"),
        ("x86_64", "script", "ape/ape.lds", "ape.lds"),
        ("x86_64", "ape", "ape/ape.S", "ape.o"),
    ]:
        _startup_file(
            name = cpu + "_" + name,
            clang = select({
                "@llvm//constraints/libc:cosmo_source": ":stage1_clang",
                "//conditions:default": ":platform_clang",
            }),
            headers = headers,
            normalize = "libc/integral/normalize.inc",
            out = "startup/" + cpu + "/" + out,
            src = src,
            triple = cpu + "-unknown-linux-gnu",
            visibility = ["//visibility:public"],
        )
