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

def _instrument(ctx, copy):
    args = ctx.actions.args()
    args.add(ctx.executable.program)
    args.add("--instrument")

    # fork returns twice. Inferring earlier calls from successor counts
    # would charge pre-fork work once per child.
    args.add("--conservative-instrumentation")
    args.add("--no-huge-pages")
    args.add(ctx.file._runtime, format = "--runtime-instrumentation-lib=%s")
    args.add("--instrumentation-binpath=/proc/self/exe")

    # The worker opens each workload's output directory before launch.
    args.add("--instrumentation-file=/proc/self/fd/9/profile")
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

def _symlink_dir(link):
    name = link.path.rpartition("/")[2]
    if name.endswith(".so") or ".so." in name:
        return link.path.rpartition("/")[0] or "."
    return None

def _train(ctx, target, copy, part):
    workload = target[WorkloadInfo]
    program = ctx.attr.program[DefaultInfo]

    # Bazel stages the runfiles tree beside the original executable.
    # The copy runs from a different directory on a target-compatible worker.
    env = dict(workload.env, RUNFILES_DIR = program.files_to_run.executable.path + ".runfiles")
    args = ctx.actions.args()
    args.add(part.path)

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
    for links, root in [
        (program.default_runfiles.symlinks, runfiles_root),
        (program.default_runfiles.root_symlinks, env["RUNFILES_DIR"]),
    ]:
        args.add_joined(
            links.to_list(),
            map_each = _symlink_dir,
            format_each = root.replace("%", "%%") + "/%s",
            join_with = ":",
            omit_if_empty = False,
            uniquify = True,
        )
    args.add(copy)
    args.add_all(workload.args, expand_directories = False)

    # merge-fdata silently skips empty inputs. Check every run before merging.
    ctx.actions.run_shell(
        command = """
set -eu
out="$1"
shift
for paths in "$1" "$2" "$3"; do
    if [[ -n "$paths" ]]; then
        export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$paths"
    fi
done
shift 3
exec 9<"$out"
"$@"
shopt -s nullglob
parts=("$out"/*.fdata)
(( ${#parts[@]} )) || { echo "Missing BOLT profile: $out" >&2; exit 1; }
for file in "${parts[@]}"; do
    test -s "$file" || { echo "Empty BOLT profile: $file" >&2; exit 1; }
done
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
    # Preserve argv[0] for multicall programs.
    copy = ctx.actions.declare_file("%s.instr/%s" % (ctx.label.name, ctx.executable.program.basename))
    _instrument(ctx, copy)
    parts = []
    for target in sorted(ctx.attr.workloads, key = lambda t: str(t.label)):
        key = target[WorkloadInfo].key
        part = ctx.actions.declare_directory("%s.parts/%s" % (ctx.label.name, key))
        _train(ctx, target, copy, part)
        parts.append(part)

    profile = ctx.actions.declare_file(ctx.label.name + ".fdata")
    args = ctx.actions.args()
    args.add(ctx.executable._merge)
    args.add(profile)
    args.add_all(parts)

    # The instrumentation runtime emits legacy edge records. Keep any
    # format markers first and canonicalize only the generated records.
    ctx.actions.run_shell(
        command = """
set -euo pipefail
merge="$1"
out="$2"
shift 2
"$merge" "$@" | {
    while IFS= read -r line; do
        case "$line" in
            boltedcollection|no_lbr*) printf '%s\\n' "$line" ;;
            *) { printf '%s\\n' "$line"; cat; } | LC_ALL=C sort; break ;;
        esac
    done
} > "$out"
test -s "$out"
""",
        arguments = [args],
        tools = [ctx.executable._merge],
        inputs = parts,
        outputs = [profile],
        mnemonic = "BoltMerge",
        progress_message = "Merging BOLT profiles for %{label}",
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
        "_runtime": attr.label(default = "@llvm-project//hermetic_llvm_bolt_runtime:bolt_rt_instr", allow_single_file = [".a"]),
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

Bazel builds program in its current configuration, instruments a copy
and runs each workload on a worker compatible with the
target platform. Multiple runs are merged with merge-fdata. The original
executable is unchanged.

Use a dynamically linked GNU/Linux x86-64 or AArch64 executable with symbols
and retained relocations. Set features = ["emit_relocs"] on the link target.
Pass this profile and the same executable to llvm_bolt_binary.
""",
    inherit_attrs = _bolt_profile,
)
