"""Private BOLT experiment. Only the fixture may load these rules."""

load(":providers.bzl", "WorkloadInfo")

visibility("//tests/bolt")

_RUNNER = Label("//rules/private/fdo:runner_type")
_BOLT = Label("@llvm-project//bolt:llvm-bolt")
_Profile = provider(fields = ["original"])

def _profile_impl(ctx):
    original = ctx.executable.original
    files_to_run = ctx.attr.original[DefaultInfo].files_to_run
    parts = []
    copies = []
    for workload in sorted(ctx.attr.workloads, key = lambda t: str(t.label)):
        spec = workload[WorkloadInfo]

        # BOLT embeds its output filename at instrumentation time. Keep both
        # this action and the target-platform run in unmapped execroot paths.
        key = str(workload.label).replace("_", "_U").replace("/", "_S").replace(":", "_C")
        stem = ctx.label.name + "/" + key
        copy = ctx.actions.declare_file(stem + ".instr")
        part = ctx.actions.declare_file(stem + ".fdata")
        args = ctx.actions.args()
        args.add(original)
        args.add("--instrument")
        args.add(ctx.file._runtime, format = "--runtime-instrumentation-lib=%s")
        args.add("--instrumentation-binpath=/proc/self/exe")
        args.add(part, format = "--instrumentation-file=%s")
        args.add("-o", copy)
        ctx.actions.run(
            executable = ctx.executable._bolt,
            env = {"PATH": ""},
            arguments = [args],
            inputs = [original, ctx.file._runtime],
            outputs = [copy],
            mnemonic = "BoltInstrument",
            toolchain = None,
        )
        env = dict(spec.env)

        # tools stages the runfiles tree beside the original executable.
        # Its manifest may contain absolute paths on the Bazel client.
        env["RUNFILES_DIR"] = files_to_run.executable.path + ".runfiles"
        argv = ctx.actions.args()
        argv.add(part)
        argv.add(copy)
        argv.add_all(spec.args, expand_directories = False)

        # merge-fdata silently accepts an empty part. Check it at the source.
        ctx.actions.run_shell(
            command = """
out="$1"
shift
"$@" || exit $?
test -s "$out" || { echo "Missing or empty BOLT profile: $out" >&2; exit 1; }
""",
            arguments = [argv],
            inputs = spec.inputs,
            tools = [copy, files_to_run],
            env = env,
            outputs = [part],
            mnemonic = "BoltTrain",
            exec_group = "train",
        )
        copies.append(copy)
        parts.append(part)
    profile = parts[0]
    if len(parts) > 1:
        profile = ctx.actions.declare_file(ctx.label.name + ".fdata")
        args = ctx.actions.args()
        args.add("-o", profile)
        args.add_all(parts)
        ctx.actions.run(
            executable = ctx.executable._merge,
            arguments = [args],
            inputs = parts,
            outputs = [profile],
            mnemonic = "BoltMerge",
            toolchain = None,
        )
    return [
        DefaultInfo(files = depset([profile])),
        _Profile(original = original),
        OutputGroupInfo(copies = depset(copies), parts = depset(parts)),
    ]

experiment_profile = rule(
    implementation = _profile_impl,
    attrs = {
        "original": attr.label(executable = True, cfg = "target", mandatory = True),
        "workloads": attr.label_list(mandatory = True, allow_empty = False, providers = [WorkloadInfo]),
        "_bolt": attr.label(default = _BOLT, executable = True, cfg = "exec"),
        "_merge": attr.label(default = "@llvm-project//bolt:merge-fdata", executable = True, cfg = "exec"),
        "_runtime": attr.label(default = "@llvm-project//bolt/runtime:bolt_rt_instr", allow_single_file = [".a"]),
    },
    exec_groups = {"train": exec_group(toolchains = [_RUNNER])},
)

def _rewrite_impl(ctx):
    original = ctx.executable.original
    profile = ctx.attr.profile
    if _Profile in profile and profile[_Profile].original != original:
        fail("The profile was generated from a different executable")
    output = ctx.actions.declare_file(ctx.label.name)
    args = ctx.actions.args()
    args.add(original)
    args.add(ctx.file.profile, format = "--data=%s")
    args.add("--reorder-blocks=ext-tsp")
    args.add("--reorder-functions=cdsort")
    args.add("--relocs")
    args.add("--report-stale")
    args.add("--stale-threshold=0")

    # Avoid padding the small fixture to huge page boundaries.
    args.add("--no-huge-pages")
    args.add("--bolt-info=false")
    args.add("--dyno-stats")
    args.add("-o", output)
    ctx.actions.run(
        executable = ctx.executable._bolt,
        env = {"PATH": ""},
        inputs = [original, ctx.file.profile],
        arguments = [args],
        outputs = [output],
        mnemonic = "BoltRewrite",
        toolchain = None,
    )
    target = ctx.attr.original
    providers = [DefaultInfo(executable = output, runfiles = target[DefaultInfo].default_runfiles)]
    if RunEnvironmentInfo in target:
        providers.append(target[RunEnvironmentInfo])
    return providers

experiment_rewrite = rule(
    implementation = _rewrite_impl,
    executable = True,
    attrs = {
        "original": attr.label(executable = True, cfg = "target", mandatory = True),
        "profile": attr.label(allow_single_file = [".fdata"], mandatory = True),
        "_bolt": attr.label(default = _BOLT, executable = True, cfg = "exec"),
    },
)
