"""Build the executable variant of a profiled target."""

load(":optimization.bzl", "FDO_MACRO_ATTRS", "declare_fdo_profile", "fdo_rule_attrs", "optimized_target", "profile_output_groups")
load(":transitions.bzl", "prepare")

visibility("//rules/experimental")

def _fdo_binary_impl(ctx):
    target = optimized_target(ctx)
    executable = ctx.executable.target
    name = ctx.label.name
    if executable.extension == "exe" and not name.endswith(".exe"):
        name += ".exe"
    output = ctx.actions.declare_file(name)
    ctx.actions.symlink(output = output, target_file = executable, is_executable = True)
    providers = [
        DefaultInfo(
            executable = output,
            default_runfiles = target[DefaultInfo].default_runfiles,
            data_runfiles = target[DefaultInfo].data_runfiles,
        ),
        profile_output_groups(ctx),
    ]
    if RunEnvironmentInfo in target:
        providers.append(target[RunEnvironmentInfo])
    return providers

_fdo_binary = rule(
    implementation = _fdo_binary_impl,
    attrs = fdo_rule_attrs(executable = True),
    cfg = prepare,
    executable = True,
)

def _llvm_fdo_binary_impl(name, target, workloads, profile, context_sensitive, cs_profile, visibility, **kwargs):
    labels = declare_fdo_profile(
        name,
        program = target,
        workloads = workloads,
        profile = profile,
        context_sensitive = context_sensitive,
        cs_profile = cs_profile,
        **kwargs
    )
    _fdo_binary(
        name = name,
        target = target,
        context_sensitive = context_sensitive,
        workloads = workloads,
        native_profile = labels.native_profile,
        profdata = labels.profdata,
        native_cs_profile = labels.native_cs_profile,
        cs_profdata = labels.cs_profdata,
        visibility = visibility,
        **kwargs
    )

llvm_fdo_binary = macro(
    implementation = _llvm_fdo_binary_impl,
    doc = """Build an optimized variant of an executable using LLVM profile data.

With workloads, Bazel builds an instrumented copy of target in opt mode,
runs it once per workload, and rebuilds it with the collected counts.
Set context_sensitive = True to repeat training after inlining.

To reuse existing counts, supply profile instead of workloads and optionally
cs_profile for the post-inlining counts. The resulting executable preserves
the original runfiles and run environment. The fdo_profile and, when present,
cs_fdo_profile output groups expose the indexed files separately.

On Linux, bazel run can fail if the linked executable searches for shared
libraries in the original target's runfiles tree. Package the libraries
from this wrapper's runfiles at paths the executable can resolve.
""",
    inherit_attrs = _fdo_binary,
    attrs = FDO_MACRO_ATTRS,
)
