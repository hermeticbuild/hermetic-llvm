"""Build the executable variant of a profiled target."""

load(":optimization.bzl", "OPTIMIZATION_ATTRS", "declare_optimized_target", "optimized_attrs")

visibility("//fdo")

def _optimized_binary_impl(ctx):
    [target] = ctx.attr.target
    actual = target[DefaultInfo]
    executable = actual.files_to_run.executable
    name = ctx.label.name
    if executable.extension == "exe" and not name.endswith(".exe"):
        name += ".exe"
    output = ctx.actions.declare_file(name)
    ctx.actions.symlink(output = output, target_file = executable, is_executable = True)
    providers = [
        DefaultInfo(executable = output, runfiles = actual.default_runfiles),
        OutputGroupInfo(fdo_profile = ctx.attr.index[DefaultInfo].files),
    ]
    if RunEnvironmentInfo in target:
        providers.append(target[RunEnvironmentInfo])
    return providers

_optimized_binary = rule(
    implementation = _optimized_binary_impl,
    attrs = optimized_attrs(executable = True),
    executable = True,
)

def _llvm_optimized_binary_impl(name, visibility, **kwargs):
    declare_optimized_target(
        name = name,
        product = _optimized_binary,
        visibility = visibility,
        **kwargs
    )

llvm_optimized_binary = macro(
    implementation = _llvm_optimized_binary_impl,
    doc = "Train and rebuild an existing executable using LLVM IR profiles.",
    inherit_attrs = _optimized_binary,
    attrs = OPTIMIZATION_ATTRS,
)
