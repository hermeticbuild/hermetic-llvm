"""Build the executable variant of a profiled target."""

load(":optimization.bzl", "OPTIMIZATION_ATTRS", "declare_optimized_target", "optimized_attrs")
load(":transitions.bzl", "prepare")

visibility("//fdo")

def _optimized_binary_impl(ctx):
    [target] = ctx.attr.target
    executable = ctx.executable.target
    name = ctx.label.name
    if executable.extension == "exe" and not name.endswith(".exe"):
        name += ".exe"
    output = ctx.actions.declare_file(name)
    ctx.actions.symlink(output = output, target_file = executable, is_executable = True)
    providers = [
        DefaultInfo(executable = output, runfiles = target[DefaultInfo].default_runfiles),
        OutputGroupInfo(fdo_profile = [ctx.file.index]),
    ]
    if RunEnvironmentInfo in target:
        providers.append(target[RunEnvironmentInfo])
    return providers

_optimized_binary = rule(
    implementation = _optimized_binary_impl,
    attrs = optimized_attrs(executable = True),
    cfg = prepare,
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
    doc = "Train and rebuild an executable using the configured LLVM instrumentation mode.",
    inherit_attrs = _optimized_binary,
    attrs = OPTIMIZATION_ATTRS,
)
