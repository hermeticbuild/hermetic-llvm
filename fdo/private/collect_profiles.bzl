"""Execute a target-configured program on a compatible worker."""

load(":providers.bzl", "RawProfilesInfo", "WorkloadInfo")
load(":transitions.bzl", "instrument")

visibility("private")

_RUNNER = Label("//fdo/private:runner_type")

_DriverInfo = provider(
    doc = "The shared libraries explicitly linked by the training program.",
    fields = {"libraries": "Labels of the driver's direct dynamic dependencies."},
)

def _driver_impl(target, ctx):
    if "fdo_instrument" in ctx.disabled_features:
        fail("Training %s requires the fdo_instrument feature" % target.label)
    return [_DriverInfo(libraries = [dep.label for dep in getattr(ctx.rule.attr, "dynamic_deps", [])])]

_driver = aspect(implementation = _driver_impl)

def _label(target):
    return str(target.label)

def _collect_profiles_impl(ctx):
    [program] = ctx.attr.program
    if ctx.attr.library:
        [library] = ctx.attr.library
        if library.label not in program[_DriverInfo].libraries:
            fail("%s must list %s in dynamic_deps" % (program.label, library.label))

    directories = []
    for target in sorted(ctx.attr.workloads, key = _label):
        workload = target[WorkloadInfo]

        # Give each workload a stable path when other workloads change.
        # '%' introduces substitutions in LLVM_PROFILE_FILE.
        key = _label(target).replace("_", "__").replace("/", "_s").replace(":", "_c").replace("%", "_p")
        directory = ctx.actions.declare_directory("%s.raw/%s" % (ctx.label.name, key))
        if "%" in directory.path:
            fail("LLVM_PROFILE_FILE interprets '%' in the output path: " + directory.path)
        directories.append(directory)
        args = ctx.actions.args()
        args.add_all(workload.args, expand_directories = False)
        ctx.actions.run(
            executable = ctx.executable.program,
            inputs = workload.inputs,
            outputs = [directory],
            arguments = [args],
            # A driver and its shared libraries can each write a profile.
            # Keep training unmapped until Bazel can map paths in action env.
            env = dict(workload.env, LLVM_PROFILE_FILE = directory.path + "/%m.profraw"),
            mnemonic = "FdoTrain",
            progress_message = "Training %s with %s" % (program.label, target.label),
            toolchain = _RUNNER,
        )

    return [RawProfilesInfo(directories = directories)]

collect_profiles = rule(
    implementation = _collect_profiles_impl,
    attrs = {
        "library": attr.label(cfg = instrument),
        "program": attr.label(
            mandatory = True,
            executable = True,
            cfg = instrument,
            aspects = [_driver],
        ),
        "workloads": attr.label_list(mandatory = True, allow_empty = False, providers = [WorkloadInfo]),
    },
    provides = [RawProfilesInfo],
    toolchains = [_RUNNER],
)
