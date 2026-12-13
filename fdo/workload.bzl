"""Inputs for one invocation of a program under training."""

load("@bazel_lib//lib:strings.bzl", "split_args")

WorkloadInfo = provider(
    doc = "One execution of the instrumented binary or driver.",
    fields = {
        "args": "List of literal strings and File arguments.",
        "env": "Explicit environment variables.",
        "inputs": "Depset of declared input files.",
    },
)

def _argument(ctx, arg, files):
    if "$(" not in arg:
        return arg
    if not arg.startswith("$(execpath ") or not arg.endswith(")"):
        fail("Expected a literal or a whole $(execpath label) argument, got %r" % arg)

    # expand_location shell-quotes paths containing spaces. Recover the
    # declared File so it stays a single argument without running a shell.
    paths = split_args(ctx.expand_location(arg, targets = ctx.attr.data))
    file = files.get(paths[0].removeprefix("./")) if len(paths) == 1 else None
    if not file:
        fail("%s must refer to one file in data" % arg)
    return file

def _llvm_workload_impl(ctx):
    if "LLVM_PROFILE_FILE" in ctx.attr.env:
        fail("LLVM_PROFILE_FILE is reserved for profile collection")

    files = {f.path: f for f in ctx.files.data}
    return [WorkloadInfo(
        args = [_argument(ctx, arg, files) for arg in ctx.attr.args],
        env = ctx.attr.env,
        inputs = depset(ctx.files.data),
    )]

llvm_workload = rule(
    implementation = _llvm_workload_impl,
    doc = "Describe one training run. The optimization rule supplies the program.",
    attrs = {
        "args": attr.string_list(doc = "One argument per item. Use $(execpath label) for a file in data."),
        "data": attr.label_list(allow_files = True, doc = "Inputs available to the program."),
        "env": attr.string_dict(doc = "Environment variables for this run."),
    },
    provides = [WorkloadInfo],
)
