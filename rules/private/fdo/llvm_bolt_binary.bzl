"""Rewrite the exact linked executable used for BOLT training."""

load(":llvm_bolt_profile.bzl", "BoltProfileInfo", "bolt_target_compatible_with", "llvm_bolt_profile")

visibility("//rules/experimental")

def _bolt_binary_impl(ctx):
    if ctx.attr.workloads:
        fail("profile and workloads are mutually exclusive")
    target = ctx.attr.target
    executable = ctx.executable.target
    profile = ctx.attr.profile
    if BoltProfileInfo in profile and profile[BoltProfileInfo].executable != executable:
        fail("%s was trained on a different executable than %s" % (profile.label, target.label))

    output = ctx.actions.declare_file(ctx.label.name)
    args = ctx.actions.args()
    args.add(executable)
    args.add(ctx.file.profile, format = "--data=%s")
    args.add("--relocs")

    # Avoid padding every output segment to a huge page boundary.
    args.add("--no-huge-pages")
    args.add("--reorder-blocks=ext-tsp")
    args.add("--reorder-functions=cdsort")
    args.add("--report-stale")
    args.add("--stale-threshold=0")

    # Keep action paths out of the output executable's command line note.
    args.add("--bolt-info=false")
    args.add("-o", output)
    ctx.actions.run(
        executable = ctx.executable._bolt,
        arguments = [args],
        inputs = [executable, ctx.file.profile],
        outputs = [output],
        mnemonic = "BoltRewrite",
        progress_message = "Optimizing %{input} with BOLT",
        toolchain = None,
    )

    providers = [
        DefaultInfo(
            executable = output,
            default_runfiles = target[DefaultInfo].default_runfiles,
            data_runfiles = target[DefaultInfo].data_runfiles,
        ),
        OutputGroupInfo(bolt_profile = [ctx.file.profile]),
    ]
    if RunEnvironmentInfo in target:
        providers.append(target[RunEnvironmentInfo])
    return providers

_bolt_binary = rule(
    implementation = _bolt_binary_impl,
    executable = True,
    attrs = {
        "profile": attr.label(mandatory = True, allow_single_file = [".fdata"]),
        "target": attr.label(
            mandatory = True,
            executable = True,
            cfg = "target",
            doc = "Linked executable to rewrite. Enable emit_relocs on the target that owns the link.",
        ),
        "workloads": attr.label_list(),
        "_bolt": attr.label(default = "@llvm-project//bolt:llvm-bolt", executable = True, cfg = "exec"),
    },
)

def _llvm_bolt_binary_impl(name, target, profile, workloads, target_compatible_with, visibility, **kwargs):
    if profile == None:
        profile = name + "_training"
        tags = kwargs.get("tags") or []
        llvm_bolt_profile(
            name = profile,
            program = target,
            workloads = workloads,
            exec_compatible_with = kwargs.get("exec_compatible_with"),
            exec_properties = kwargs.get("exec_properties"),
            tags = tags if "manual" in tags else tags + ["manual"],
            target_compatible_with = target_compatible_with,
            testonly = kwargs.get("testonly"),
            visibility = ["//visibility:private"],
        )
        workloads = None
    _bolt_binary(
        name = name,
        target = target,
        profile = profile,
        workloads = workloads,
        target_compatible_with = bolt_target_compatible_with(target_compatible_with),
        visibility = visibility,
        **kwargs
    )

llvm_bolt_binary = macro(
    implementation = _llvm_bolt_binary_impl,
    doc = """Optimize a dynamically linked GNU/Linux x86-64 or AArch64 executable.

Supply either workloads to train instrumented copies of target or a profile
from an earlier run. Bazel runs BOLT on the original executable, preserving
its runfiles and run environment. The bolt_profile output group exposes
the .fdata used for the rewrite.

BOLT preserves the linked executable's library search paths. If they refer
to the original target's runfiles tree, bazel run can fail. Package the
libraries from this wrapper's runfiles at paths the executable can resolve.

A direct llvm_bolt_profile dependency must have trained the same executable.
For a supplied file you must ensure it matches the linked image. BOLT can
reject stale branch offsets but cannot verify the identity of the image.
""",
    inherit_attrs = _bolt_binary,
    attrs = {
        "profile": attr.label(
            allow_single_file = [".fdata"],
            doc = "An llvm_bolt_profile target or a matching .fdata file. Skips workload training.",
        ),
        "workloads": attr.label_list(
            doc = "One or more llvm_workload targets for BOLT training when profile is omitted.",
        ),
    },
)
