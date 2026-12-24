"""Build the executable variant of a profiled target."""

load(":collect_profiles.bzl", "WINDOWS_CONSTRAINT_ATTR", "adjacent_runtime_files")
load(":optimization.bzl", "FDO_MACRO_ATTRS", "declare_fdo_profile", "fdo_rule_attrs", "optimized_target", "profile_output_groups")
load(":transitions.bzl", "prepare")

visibility("//rules/experimental")

def _fdo_binary_impl(ctx):
    target = optimized_target(ctx)
    executable = ctx.executable.target
    name = ctx.label.name
    if executable.extension == "exe" and not name.endswith(".exe"):
        name += ".exe"
    exe_path, runtime_files = adjacent_runtime_files(ctx, target, executable)
    wrapper = exe_path[:-len(executable.basename)] + name.rsplit("/", 1)[-1]

    # Stage the last runfile at each Windows path and none under a staged
    # directory. A runfile at the wrapper's path stays only at its original path.
    staged = {path.lower(): (path, f) for path, f in runtime_files}
    directories = tuple([key + "/" for key, (_, f) in staged.items() if f.is_directory])
    siblings = [
        (path, f)
        for key, (path, f) in staged.items()
        if key != wrapper.lower() and not key.startswith(directories)
    ]
    root = ctx.label.name + ".fdo/"
    output = ctx.actions.declare_file(root + wrapper if siblings else name)
    ctx.actions.symlink(output = output, target_file = executable, is_executable = True)
    additional_runfiles = [output]
    for path, sibling in siblings:
        declare = ctx.actions.declare_directory if sibling.is_directory else ctx.actions.declare_file
        out_file = declare(root + path)
        ctx.actions.symlink(output = out_file, target_file = sibling)
        additional_runfiles.append(out_file)
    runfiles = ctx.runfiles(additional_runfiles).merge(target[DefaultInfo].default_runfiles)
    providers = [
        DefaultInfo(executable = output, runfiles = runfiles),
        profile_output_groups(ctx, additional_runfiles = additional_runfiles),
    ]
    if RunEnvironmentInfo in target:
        providers.append(target[RunEnvironmentInfo])
    return providers

_fdo_binary = rule(
    implementation = _fdo_binary_impl,
    attrs = fdo_rule_attrs(executable = True) | {"_windows": WINDOWS_CONSTRAINT_ATTR},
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

On Windows, files such as DLLs next to the target's executable are staged
next to the optimized executable, together with the sibling lib directory
of an executable in a bin directory. A genrule that runs it through $(execpath)
does not see its runfiles, so list a filegroup selecting the
additional_runfiles output group in tools as well.

On Linux, bazel run can fail if the linked executable searches for shared
libraries in the original target's runfiles tree. Package the libraries
from this wrapper's runfiles at paths the executable can resolve.
""",
    inherit_attrs = _fdo_binary,
    attrs = FDO_MACRO_ATTRS,
)
