"""Execute a target-configured program on a compatible worker."""

load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load(":providers.bzl", "RawProfilesInfo", "WorkloadInfo")
load(":transitions.bzl", "instrument")

visibility("private")

_RUNNER = Label("//rules/private/fdo:runner_type")

_TargetInfo = provider(
    doc = "Target settings used to check training and profile use.",
    fields = {
        "disabled_features": "Features disabled on the target or its package.",
        "libraries": "Direct dynamic dependencies, inspected only for library training.",
    },
)

def _target_impl(_target, ctx):
    return [_TargetInfo(
        disabled_features = ctx.disabled_features,
        libraries = getattr(ctx.rule.attr, "dynamic_deps", []),
    )]

fdo_target = aspect(implementation = _target_impl)

def require_features(target, features):
    """Catch features disabled by the package or target, invisible to transitions."""
    for feature in features:
        if feature in target[_TargetInfo].disabled_features:
            fail("FDO on %s requires the %s feature" % (target.label, feature))

def _collect_profiles_impl(ctx):
    [program] = ctx.attr.program

    # rules_cc 0.2.29 gates both instrument features on fdo_instrument.
    required = ["fdo_instrument"]
    if ctx.attr.native_base_profile:
        required.extend(["cs_fdo_instrument", "fdo_optimize"])
    linux = ctx.target_platform_has_constraint(ctx.attr._linux[platform_common.ConstraintValueInfo])
    image = None
    require_features(program, required)
    if ctx.attr.library:
        [library] = ctx.attr.library
        require_features(library, required)
        linker_input = library[CcSharedLibraryInfo].linker_input
        deps = program[_TargetInfo].libraries
        if type(deps) != "list" or not any([
            CcSharedLibraryInfo in dep and dep[CcSharedLibraryInfo].linker_input == linker_input
            for dep in deps
        ]):
            fail("%s must list %s in dynamic_deps in the same configuration" % (program.label, library.label))
        if linux:
            # The first library is the driver's direct DSO. rules_cc may
            # append other precompiled libraries to the same linker input.
            linked = linker_input.libraries[0]
            image = linked.resolved_symlink_dynamic_library or linked.dynamic_library

    directories = {}
    for target in sorted(ctx.attr.workloads, key = lambda t: str(t.label)):
        workload = target[WorkloadInfo]

        # Give each workload a stable path when other workloads change.
        key = workload.key
        directory = ctx.actions.declare_directory("%s.raw/%s" % (ctx.label.name, key))
        if "%" in directory.path:
            fail("LLVM_PROFILE_FILE interprets '%' in the output path: " + directory.path)
        directories[key] = directory
        args = ctx.actions.args()
        args.add(directory.path)
        args.add(ctx.executable._readelf.path if linux else "")
        args.add(ctx.executable.program)
        args.add_all(workload.args, expand_directories = False)
        ctx.actions.run_shell(
            # Resolve the absolute path on the worker, before a workload can
            # chdir. A missing build ID makes compiler-rt ignore the entire
            # pattern, so check the executable before requesting %b.
            command = """
set -eu
pattern='%m-%p.profraw'
if [[ -n "$2" && "$("$2" -n "$3" 2>/dev/null)" == *"Build ID:"* ]]; then
    pattern="%b-$pattern"
fi
export LLVM_PROFILE_FILE="$PWD/$1/$pattern"
shift 2
exec "$@"
""",
            inputs = workload.inputs,
            tools = [program[DefaultInfo].files_to_run] + workload.tools + ([ctx.executable._readelf] if linux else []),
            outputs = [directory],
            arguments = [args],
            env = workload.env,
            mnemonic = "FdoTrain",
            progress_message = "Training %s with %s" % (program.label, target.label),
            toolchain = _RUNNER,
        )

    return [RawProfilesInfo(directories = directories, library = image)]

collect_profiles = rule(
    implementation = _collect_profiles_impl,
    attrs = {
        "library": attr.label(cfg = instrument, aspects = [fdo_target], providers = [CcSharedLibraryInfo]),
        "native_base_profile": attr.label(),
        "program": attr.label(
            mandatory = True,
            executable = True,
            cfg = instrument,
            aspects = [fdo_target],
        ),
        "workloads": attr.label_list(mandatory = True, allow_empty = False, providers = [WorkloadInfo]),
        "_linux": attr.label(default = "@platforms//os:linux"),
        "_readelf": attr.label(default = "//tools:llvm-readelf", cfg = "exec", executable = True, allow_single_file = True),
    },
    provides = [RawProfilesInfo],
    toolchains = [_RUNNER],
)
