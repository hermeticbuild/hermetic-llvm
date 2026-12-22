"""Index each workload independently and combine the resulting profiles."""

load(":providers.bzl", "RawProfilesInfo")
load(":transitions.bzl", "train")

visibility("private")

def _merge(ctx, inputs, output, *, raw):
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
        mnemonic = "FdoIndex" if raw else "FdoMerge",
        progress_message = "Indexing LLVM profiles for %{label}" if raw else "Merging LLVM profiles for %{label}",
        toolchain = None,
    )

def _scale(ctx, input, weight, output):
    args = ctx.actions.args()
    args.add("merge")
    args.add("-failure-mode", "any")
    args.add("-o", output)

    # The bundled llvm-profdata rejects --weighted-input=<weight>,<file>.
    args.add("--weighted-input")
    args.add(input, format = "%d,%%s" % weight)
    ctx.actions.run(
        executable = ctx.executable._profdata,
        arguments = [args],
        inputs = [input],
        outputs = [output],
        execution_requirements = {"supports-path-mapping": "1"},
        mnemonic = "FdoWeight",
        progress_message = "Weighting LLVM profiles for %{label}",
        toolchain = None,
    )

def _merge_profiles_impl(ctx):
    collection = ctx.attr.collection[RawProfilesInfo]
    directories = collection.directories
    if collection.weights == [1]:
        _merge(ctx, directories, ctx.outputs.out, raw = True)
        return

    # An empty directory contributes no files, so even -failure-mode any
    # accepts it alongside a valid profile. Index each workload separately
    # to catch programs that exit without flushing their counters.
    parts = []
    for directory, weight in zip(directories, collection.weights):
        part = ctx.actions.declare_file("%s.parts/%s.profdata" % (ctx.label.name, directory.basename))
        _merge(ctx, [directory], part, raw = True)
        if weight != 1:
            # A weighted merge copies an indirect call target first seen in a
            # later input without its weight. Scale each index on its own,
            # which also leaves the unweighted index reusable.
            scaled = ctx.outputs.out if len(directories) == 1 else ctx.actions.declare_file(
                "%s.weighted/%s.profdata" % (ctx.label.name, directory.basename),
            )
            _scale(ctx, part, weight, scaled)
            part = scaled
        parts.append(part)
    if len(parts) > 1:
        _merge(ctx, parts, ctx.outputs.out, raw = False)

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
