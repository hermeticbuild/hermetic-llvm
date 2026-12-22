"""Index each workload independently and combine the resulting profiles."""

load(":providers.bzl", "RawProfilesInfo")
load(":transitions.bzl", "train")

visibility("private")

def _merge(ctx, inputs, weights, output, *, raw):
    args = ctx.actions.args()
    args.add("merge")
    args.add("-failure-mode", "any")
    args.add("-o", output)

    # Without weights, keep the command line and its cache key unchanged.
    if all([weight == 1 for weight in weights]):
        args.add_all(inputs, expand_directories = False)
    else:
        for input, weight in zip(inputs, weights):
            # The bundled llvm-profdata rejects --weighted-input=<weight>,<file>.
            args.add_all(
                [input],
                before_each = "--weighted-input",
                expand_directories = False,
                format_each = "%d,%%s" % weight,
            )
    ctx.actions.run(
        executable = ctx.executable._profdata,
        arguments = [args],
        inputs = inputs,
        outputs = [output],
        execution_requirements = {"supports-path-mapping": "1"},
        mnemonic = "FdoIndex" if raw else "FdoMerge",
        progress_message = "Indexing LLVM profiles for %{label}" if raw else "Merging LLVM profiles for %{label}",
        toolchain = None,
    )

def _merge_profiles_impl(ctx):
    collection = ctx.attr.collection[RawProfilesInfo]
    directories = collection.directories
    if len(directories) == 1:
        _merge(ctx, directories, collection.weights, ctx.outputs.out, raw = True)
    else:
        # An empty directory contributes no files, so even -failure-mode any
        # accepts it alongside a valid profile. Index each workload separately
        # to catch programs that exit without flushing their counters.
        parts = []
        for directory in directories:
            part = ctx.actions.declare_file("%s.parts/%s.profdata" % (ctx.label.name, directory.basename))
            _merge(ctx, [directory], [1], part, raw = True)
            parts.append(part)

        # Weigh only the final merge so a new mix reuses each workload's index.
        _merge(ctx, parts, collection.weights, ctx.outputs.out, raw = False)

merge_profiles = rule(
    implementation = _merge_profiles_impl,
    cfg = train,
    attrs = {
        "collection": attr.label(mandatory = True, providers = [RawProfilesInfo]),
        "instrumentation": attr.string(),
        "out": attr.output(mandatory = True),
        "_profdata": attr.label(
            default = "//tools:llvm-profdata",
            cfg = "exec",
            executable = True,
            allow_files = True,
        ),
    },
)
