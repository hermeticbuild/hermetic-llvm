"""Index each workload independently and combine the resulting profiles."""

load(":providers.bzl", "RawProfilesInfo")
load(":transitions.bzl", "collect")

visibility("private")

def _merge(ctx, inputs, output, mnemonic):
    args = ctx.actions.args()
    args.add("merge")
    args.add("-failure-mode", "any")
    args.add("-o", output)
    args.add_all(inputs, expand_directories = False)
    ctx.actions.run(
        executable = ctx.executable._profdata,
        arguments = [args],
        inputs = inputs,
        outputs = [output],
        execution_requirements = {"supports-path-mapping": "1"},
        mnemonic = mnemonic,
        progress_message = "Indexing LLVM profiles for %{label}",
        toolchain = None,
    )

def _merge_profiles_impl(ctx):
    directories = ctx.attr.collection[RawProfilesInfo].directories
    if len(directories) == 1:
        _merge(ctx, directories, ctx.outputs.out, "FdoIndex")
    else:
        # llvm-profdata accepts an empty directory alongside a valid one.
        # Index separately so a program that never flushed its counters fails.
        parts = []
        for directory in directories:
            part = ctx.actions.declare_file("%s.parts/%s.profdata" % (ctx.label.name, directory.basename))
            _merge(ctx, [directory], part, "FdoPart")
            parts.append(part)
        _merge(ctx, parts, ctx.outputs.out, "FdoIndex")

merge_profiles = rule(
    implementation = _merge_profiles_impl,
    cfg = collect,
    attrs = {
        "collection": attr.label(mandatory = True, providers = [RawProfilesInfo]),
        "out": attr.output(mandatory = True),
        "_profdata": attr.label(
            default = "//tools:llvm-profdata",
            cfg = "exec",
            executable = True,
            allow_files = True,
        ),
    },
)
