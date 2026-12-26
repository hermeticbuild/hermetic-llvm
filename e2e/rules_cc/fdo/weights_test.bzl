"""Check how workload weights reach llvm-profdata."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")

visibility("private")

def _describe(action):
    """Reduce an action to its mnemonic, workload names and any weight."""
    argv = action.argv
    inputs = [action.mnemonic]
    weighted = False
    for arg in argv[argv.index("-o") + 2:]:
        if arg == "--weighted-input":
            weighted = True
            continue

        # Paths end with the escaped workload label, where _C stands for ':'.
        name = arg.split("/")[-1].removesuffix(".profdata").split("_C")[-1]
        if weighted:
            name = "--weighted-input %s,%s" % (arg.partition(",")[0], name)
        weighted = False
        inputs.append(name)
    return " ".join(inputs)

def _weights_test_impl(ctx):
    env = analysistest.begin(ctx)
    actions = [
        _describe(a)
        for a in analysistest.target_actions(env)
        if a.mnemonic in ["FdoIndex", "FdoWeight", "FdoMerge"]
    ]
    asserts.equals(env, ctx.attr.actions, actions)
    return analysistest.end(env)

weights_test = analysistest.make(
    _weights_test_impl,
    attrs = {
        "actions": attr.string_list(
            doc = "Each llvm-profdata action as its mnemonic and inputs reduced to workload names, prefixed with '--weighted-input <weight>,' when weighted.",
        ),
    },
)
