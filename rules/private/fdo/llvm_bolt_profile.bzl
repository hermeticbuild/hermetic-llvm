"""Collect BOLT edge counts from a linked executable."""

load(":providers.bzl", "WorkloadInfo")

visibility("//rules/experimental")

def bolt_target_compatible_with(constraints):
    # Apply the same target constraints even when an imported profile skips
    # the runtime. The tools can run on a different execution platform.
    return (constraints or []) + select({
        Label("//platforms/config:linux_aarch64_gnu"): [],
        Label("//platforms/config:linux_x86_64_gnu"): [],
        "//conditions:default": [Label("@platforms//:incompatible")],
    })

BoltProfileInfo = provider(
    doc = "The executable whose machine code the BOLT profile describes.",
    fields = {"executable": "Original executable File, before instrumentation."},
)

def _instrument(ctx, copy, part):
    args = ctx.actions.args()
    args.add(ctx.executable.program)
    args.add("--instrument")
    args.add("--no-huge-pages")
    args.add(ctx.file._runtime, format = "--runtime-instrumentation-lib=%s")
    args.add("--instrumentation-binpath=/proc/self/exe")
    args.add(part, format = "--instrumentation-file=%s")
    args.add("-o", copy)
    ctx.actions.run(
        executable = ctx.executable._bolt,
        arguments = [args],
        inputs = [ctx.executable.program, ctx.file._runtime],
        outputs = [copy],
        mnemonic = "BoltInstrument",
        progress_message = "Instrumenting %{input} with BOLT",
        toolchain = None,
    )

def _shared_library_dir(file):
    if file.extension == "so" or ".so." in file.basename:
        return file.short_path.rpartition("/")[0] or "."
    return None

def _train(ctx, target, copy, part):
    workload = target[WorkloadInfo]
    program = ctx.attr.program[DefaultInfo]

    # Bazel stages the runfiles tree beside the original executable.
    # The copy runs from a different directory on a target-compatible worker.
    env = dict(workload.env, RUNFILES_DIR = program.files_to_run.executable.path + ".runfiles")
    args = ctx.actions.args()
    args.add(part)

    # The copy can have a different $ORIGIN, including after an FDO transition.
    # Load shared libraries from the original program's declared runfiles.
    runfiles_root = env["RUNFILES_DIR"] + "/" + ctx.workspace_name
    args.add_joined(
        program.default_runfiles.files,
        map_each = _shared_library_dir,
        format_each = runfiles_root.replace("%", "%%") + "/%s",
        join_with = ":",
        expand_directories = False,
        omit_if_empty = False,
        uniquify = True,
    )
    args.add(copy)
    args.add_all(workload.args, expand_directories = False)

    # merge-fdata silently skips empty inputs. Check every run before merging.
    ctx.actions.run_shell(
        command = """
out="$1"
if [ -n "$2" ]; then
    export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$2"
fi
shift 2
"$@" || exit $?
test -s "$out" || { echo "Missing or empty BOLT profile: $out" >&2; exit 1; }
""",
        arguments = [args],
        inputs = workload.inputs,
        tools = [copy, program.files_to_run],
        env = env,
        outputs = [part],
        mnemonic = "BoltTrain",
        progress_message = "Training %s with %s for BOLT" % (ctx.attr.program.label, target.label),
        exec_group = "train",
    )

def _bolt_profile_impl(ctx):
    parts = []
    for target in sorted(ctx.attr.workloads, key = lambda t: str(t.label)):
        # BOLT embeds the filename and truncates it on exit. Give each run
        # its own copy and keep paths unmapped across these two actions.
        # Each copy keeps the program's file name, which multi-call tools
        # read from argv[0].
        workload = target[WorkloadInfo]
        if workload.weight != 1:
            fail("BOLT does not support workload weights, but %s sets weight = %d" % (target.label, workload.weight))
        key = workload.key
        copy = ctx.actions.declare_file("%s.instr/%s/%s" % (ctx.label.name, key, ctx.executable.program.basename))
        part = ctx.actions.declare_file("%s.parts/%s.fdata" % (ctx.label.name, key))
        _instrument(ctx, copy, part)
        _train(ctx, target, copy, part)
        parts.append(part)

    profile = ctx.actions.declare_file(ctx.label.name + ".fdata")
    if len(parts) == 1:
        ctx.actions.symlink(output = profile, target_file = parts[0])
    else:
        args = ctx.actions.args()
        args.add("-o", profile)
        args.add_all(parts)
        ctx.actions.run(
            executable = ctx.executable._merge,
            arguments = [args],
            inputs = parts,
            outputs = [profile],
            mnemonic = "BoltMerge",
            progress_message = "Merging BOLT profiles for %{label}",
            toolchain = None,
        )

    return [
        DefaultInfo(files = depset([profile])),
        BoltProfileInfo(executable = ctx.executable.program),
    ]

_bolt_profile = rule(
    implementation = _bolt_profile_impl,
    attrs = {
        "program": attr.label(
            mandatory = True,
            executable = True,
            cfg = "target",
            doc = "Linked executable to instrument, including any compiler FDO or ThinLTO optimizations.",
        ),
        "workloads": attr.label_list(
            mandatory = True,
            allow_empty = False,
            providers = [WorkloadInfo],
            doc = "One or more llvm_workload targets to run against instrumented copies of program.",
        ),
        "_bolt": attr.label(default = "@llvm-project//bolt:llvm-bolt", executable = True, cfg = "exec"),
        "_merge": attr.label(default = "@llvm-project//bolt:merge-fdata", executable = True, cfg = "exec"),
        "_runtime": attr.label(default = "@llvm-project//bolt/runtime:bolt_rt_instr", allow_single_file = [".a"]),
    },
    exec_groups = {"train": exec_group(toolchains = ["//rules/private/fdo:runner_type"])},
    provides = [BoltProfileInfo],
)

def _llvm_bolt_profile_impl(name, program, workloads, target_compatible_with, visibility, **kwargs):
    _bolt_profile(
        name = name,
        program = program,
        workloads = workloads,
        target_compatible_with = bolt_target_compatible_with(target_compatible_with),
        visibility = visibility,
        **kwargs
    )

llvm_bolt_profile = macro(
    implementation = _llvm_bolt_profile_impl,
    doc = """Collect one BOLT .fdata profile for an existing Linux executable.

Bazel builds program in its current configuration, instruments a separate
copy for each workload and runs the copies on workers compatible with the
target platform. Multiple runs are merged with merge-fdata. The original
executable is unchanged.

Use a dynamically linked GNU/Linux x86-64 or AArch64 executable with symbols
and retained relocations. Set features = ["emit_relocs"] on the link target.
Pass this profile and the same executable to llvm_bolt_binary.
""",
    inherit_attrs = _bolt_profile,
)
