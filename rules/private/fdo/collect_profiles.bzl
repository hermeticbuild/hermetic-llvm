"""Execute a target-configured program on a compatible worker."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(":providers.bzl", "RawProfilesInfo", "WorkloadInfo")
load(":transitions.bzl", "instrument")

visibility("private")

_RUNNER = Label("//rules/private/fdo:runner_type")

WINDOWS_CONSTRAINT_ATTR = attr.label(default = "@platforms//os:windows")

def adjacent_runtime_files(ctx, target, executable):
    """Return the runfiles that a Windows executable finds relative to itself.

    Args:
        ctx: Rule context carrying the private _windows constraint attribute.
        target: Configured target owning executable and its default runfiles.
        executable: Executable File whose runfiles directory is searched.

    Returns:
        List of (relative path, File) pairs for files and directories under
        the executable's runfiles directory, excluding executable, or [] off Windows.
    """
    if not ctx.target_platform_has_constraint(ctx.attr._windows[platform_common.ConstraintValueInfo]):
        return []
    runfiles = target[DefaultInfo].default_runfiles
    if not runfiles:
        return []
    prefix = executable.short_path[:-len(executable.basename)]
    return [
        (f.short_path[len(prefix):], f)
        for f in runfiles.files.to_list()
        if f != executable and f.short_path.startswith(prefix) and (prefix or not f.short_path.startswith("../"))
    ]

_TargetInfo = provider(
    doc = "Target settings used to check training and profile use.",
    fields = {
        "disabled_features": "Features disabled on the target or its package.",
        "libraries": "Labels of the driver's direct dynamic dependencies.",
    },
)

def _target_impl(_target, ctx):
    return [_TargetInfo(
        disabled_features = ctx.disabled_features,
        libraries = [dep.label for dep in getattr(ctx.rule.attr, "dynamic_deps", [])],
    )]

fdo_target = aspect(implementation = _target_impl)

def require_features(target, features):
    """Catch features disabled by the package or target, invisible to transitions."""
    for feature in features:
        if feature in target[_TargetInfo].disabled_features:
            fail("FDO on %s requires the %s feature" % (target.label, feature))

def _collect_profiles_impl(ctx):
    [program] = ctx.attr.program
    required = ["cs_fdo_instrument", "fdo_optimize"] if ctx.attr.native_base_profile else ["fdo_instrument"]
    require_features(program, required)
    if ctx.attr.library:
        [library] = ctx.attr.library
        require_features(library, required)
        if library.label not in program[_TargetInfo].libraries:
            fail("%s must list %s in dynamic_deps" % (program.label, library.label))

    # Isolated Windows training actions only stage program runfiles under
    # <exe>.runfiles/, so also pass those under the exe's directory directly.
    exe_dir = ctx.executable.program.dirname + "/"
    runtime_files = [
        f
        for _, f in adjacent_runtime_files(ctx, program, ctx.executable.program)
        if f.path.startswith(exe_dir)
    ]

    # Keep images separate (%m). Temporal profiles cannot merge at runtime,
    # so separate processes of the same image must also write distinct files.
    temporal = not ctx.attr.native_base_profile and ctx.attr._instrumentation[BuildSettingInfo].value == "ir_temporal"
    filename = "%m-%p.profraw" if temporal else "%m.profraw"
    directories = []
    for target in sorted(ctx.attr.workloads, key = lambda t: str(t.label)):
        workload = target[WorkloadInfo]

        # Give each workload a stable path when other workloads change.
        key = workload.key
        directory = ctx.actions.declare_directory("%s.raw/%s" % (ctx.label.name, key))
        if "%" in directory.path:
            fail("LLVM_PROFILE_FILE interprets '%' in the output path: " + directory.path)
        directories.append(directory)
        args = ctx.actions.args()
        args.add_all(workload.args, expand_directories = False)
        ctx.actions.run(
            executable = ctx.executable.program,
            inputs = depset(runtime_files, transitive = [workload.inputs]),
            outputs = [directory],
            arguments = [args],
            # Keep training unmapped until Bazel can map paths in action env.
            env = dict(workload.env, LLVM_PROFILE_FILE = directory.path + "/" + filename),
            mnemonic = "FdoTrain",
            progress_message = "Training %s with %s" % (program.label, target.label),
            toolchain = _RUNNER,
        )

    return [RawProfilesInfo(directories = directories)]

collect_profiles = rule(
    implementation = _collect_profiles_impl,
    attrs = {
        "library": attr.label(cfg = instrument, aspects = [fdo_target]),
        "native_base_profile": attr.label(),
        "program": attr.label(
            mandatory = True,
            executable = True,
            cfg = instrument,
            aspects = [fdo_target],
        ),
        "workloads": attr.label_list(mandatory = True, allow_empty = False, providers = [WorkloadInfo]),
        "_instrumentation": attr.label(default = "//config:fdo_instrumentation"),
        "_windows": WINDOWS_CONSTRAINT_ATTR,
    },
    provides = [RawProfilesInfo],
    toolchains = [_RUNNER],
)
