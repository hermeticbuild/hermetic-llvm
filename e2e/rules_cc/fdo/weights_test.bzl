"""Check how workload weights reach llvm-profdata."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")

visibility("private")

_MergeInfo = provider(
    doc = "Command lines of the profile actions behind a wrapper.",
    fields = {
        "index": "Argument lists of the FdoIndex actions.",
        "merge": "Argument lists of the FdoMerge actions.",
    },
)

def _merge_actions_impl(target, ctx):
    # The wrapper forwards what its index target registered.
    if hasattr(ctx.rule.attr, "index"):
        return [ctx.rule.attr.index[_MergeInfo]]
    return [_MergeInfo(
        index = [a.argv for a in target.actions if a.mnemonic == "FdoIndex"],
        merge = [a.argv for a in target.actions if a.mnemonic == "FdoMerge"],
    )]

_merge_actions = aspect(
    implementation = _merge_actions_impl,
    attr_aspects = ["index"],
)

def _inputs(argv):
    """Reduce the inputs after -o to the workload name and any weight."""
    inputs = []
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
    return inputs

def _weights_test_impl(ctx):
    env = analysistest.begin(ctx)
    info = analysistest.target_under_test(env)[_MergeInfo]
    if len(info.index) == 1:
        asserts.equals(env, 0, len(info.merge))
        asserts.equals(env, ctx.attr.inputs, _inputs(info.index[0]))
    else:
        asserts.equals(env, 1, len(info.merge))
        asserts.equals(env, ctx.attr.inputs, _inputs(info.merge[0]))

        # Weights apply to the final merge only, so a new mix reuses each index.
        for argv in info.index:
            asserts.false(env, "--weighted-input" in argv, "unexpected weight in %s" % argv)
    return analysistest.end(env)

weights_test = analysistest.make(
    _weights_test_impl,
    attrs = {
        "inputs": attr.string_list(
            doc = "Final merge inputs as workload names, prefixed with '--weighted-input <weight>,' when weighted.",
        ),
    },
    extra_target_under_test_aspects = [_merge_actions],
)
