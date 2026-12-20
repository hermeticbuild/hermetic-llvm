"""Index each workload independently and combine the resulting profiles."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(":profile_input.bzl", "ProfileInfo")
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

def _merge_profiles_impl(ctx):
    base = ctx.attr.base_profdata
    if base and ProfileInfo in base and (base[ProfileInfo].base or base[ProfileInfo].kind == "frontend"):
        fail("base_profile must be an IR base profile")
    directories = ctx.attr.collection[RawProfilesInfo].directories
    if len(directories) == 1:
        _merge(ctx, directories, ctx.outputs.out, raw = True)
    else:
        # An empty directory contributes no files, so even -failure-mode any
        # accepts it alongside a valid profile. Index each workload separately
        # to catch programs that exit without flushing their counters.
        parts = []
        for directory in directories:
            part = ctx.actions.declare_file("%s.parts/%s.profdata" % (ctx.label.name, directory.basename))
            _merge(ctx, [directory], part, raw = True)
            parts.append(part)
        _merge(ctx, parts, ctx.outputs.out, raw = False)
    return [ProfileInfo(base = ctx.file.base_profdata, kind = ctx.attr._mode[BuildSettingInfo].value)]

merge_profiles = rule(
    implementation = _merge_profiles_impl,
    cfg = train,
    attrs = {
        "base_profdata": attr.label(allow_single_file = [".profdata"]),
        "_mode": attr.label(default = "//config:fdo_instrumentation"),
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
