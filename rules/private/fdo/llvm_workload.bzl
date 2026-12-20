"""Inputs for one invocation of a program under training."""

load("@bazel_lib//lib:strings.bzl", "split_args")
load(":providers.bzl", "WorkloadInfo")

visibility("//rules/experimental")

# Follow rules_cc's private cc_common.escape_label convention. LLVM also
# interprets '%' in LLVM_PROFILE_FILE, even in directory names.
_PATH_ESCAPE_REPLACEMENTS = {
    "_": "_U",
    "/": "_S",
    "\\": "_B",
    ":": "_C",
    "@": "_A",
    "%": "_P",
}

def _escape_label(label):
    # Keep components below NAME_MAX even after adding output extensions.
    key = "".join([_PATH_ESCAPE_REPLACEMENTS.get(c, c) for c in str(label).elems()])

    # A complete key must never be the parent directory of another key.
    return "/".join([
        ("d" if i + 200 < len(key) else "f") + key[i:i + 200]
        for i in range(0, len(key), 200)
    ])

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

    # A bare name can search PATH when passed to execvp or posix_spawnp.
    return paths[0] if paths[0].startswith("./") else file

def _llvm_workload_impl(ctx):
    if "LLVM_PROFILE_FILE" in ctx.attr.env:
        fail("LLVM_PROFILE_FILE is reserved for profile collection")

    files = {f.path: f for f in ctx.files.data}
    return [WorkloadInfo(
        args = [_argument(ctx, arg, files) for arg in ctx.attr.args],
        env = ctx.attr.env,
        inputs = depset(ctx.files.data),
        tools = [
            dep[DefaultInfo].files_to_run
            for dep in ctx.attr.data
            if dep[DefaultInfo].files_to_run.executable
        ],
        key = _escape_label(ctx.label),
    )]

llvm_workload = rule(
    implementation = _llvm_workload_impl,
    doc = """Describe one invocation of a program during profile training.

Pass this target in the workloads of llvm_fdo_profile, llvm_fdo_binary,
llvm_fdo_shared_library, llvm_bolt_profile or llvm_bolt_binary.
Each round runs the program with these arguments, input files and
environment variables. Reuse a workload across programs and rounds.
""",
    attrs = {
        "args": attr.string_list(doc = "One argument per item. Use $(execpath label) for a file in data."),
        "data": attr.label_list(allow_files = True, doc = "Inputs available to the program."),
        "env": attr.string_dict(doc = "Environment variables for this run. Training reserves LLVM_PROFILE_FILE for the raw profiles."),
    },
    provides = [WorkloadInfo],
)
