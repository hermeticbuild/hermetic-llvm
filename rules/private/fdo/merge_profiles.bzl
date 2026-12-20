"""Index each workload independently and combine the resulting profiles."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(":profile_input.bzl", "ProfileInfo")
load(":providers.bzl", "RawProfilesInfo")
load(":transitions.bzl", "train")

visibility("private")

def _merge(ctx, inputs, output, *, raw, library = None):
    args = ctx.actions.args()
    if library:
        args.add(ctx.executable._readelf)
        args.add(library)
        args.add(ctx.executable._profdata)
    args.add("merge")

    # Parallel writers combine temporal reservoirs in worker-dependent order.
    args.add("-j", 1)
    args.add("-failure-mode", "any")
    args.add("-o", output)

    # Let Bazel expand each tree in path order, avoiding directory traversal
    # order in llvm-profdata. An empty workload must fail on its own.
    if library:
        args.add("--")
    args.add_all(inputs)
    if library:
        # Keep driver and sibling counts out of this library's profile.
        # llvm-profdata merges records with matching function names and hashes
        # even when the images have distinct build IDs.
        ctx.actions.run_shell(
            command = """
set -eu
notes=$("$1" -n "$2")
[[ "$notes" =~ "Build ID: "([[:xdigit:]]+) ]] || { echo "Missing ELF build ID for $2" >&2; exit 1; }
id=${BASH_REMATCH[1]}
shift 2
command=()
while [[ "$1" != -- ]]; do
    command+=("$1")
    shift
done
shift
profiles=()
for file do
    if [[ "${file##*/}" == "$id-"* ]]; then profiles+=("$file"); fi
done
(( ${#profiles[@]} )) || { echo "No profile for library build ID $id" >&2; exit 1; }
exec "${command[@]}" "${profiles[@]}"
""",
            tools = [ctx.executable._readelf, ctx.executable._profdata],
            arguments = [args],
            inputs = inputs + [library],
            outputs = [output],
            mnemonic = "FdoIndex",
        )
        return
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
    collection = ctx.attr.collection[RawProfilesInfo]
    directories = collection.directories
    if len(directories) == 1:
        _merge(ctx, directories.values(), ctx.outputs.out, raw = True, library = collection.library)
    else:
        # An empty directory contributes no files, so even -failure-mode any
        # accepts it alongside a valid profile. Index each workload separately
        # to catch programs that exit without flushing their counters.
        parts = []
        for key, directory in directories.items():
            part = ctx.actions.declare_file("%s.parts/%s.profdata" % (ctx.label.name, key))
            _merge(ctx, [directory], part, raw = True, library = collection.library)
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
        "_readelf": attr.label(default = "//tools:llvm-readelf", cfg = "exec", executable = True, allow_single_file = True),
        "_profdata": attr.label(
            default = "//tools:llvm-profdata",
            cfg = "exec",
            executable = True,
            allow_files = True,
        ),
    },
)
