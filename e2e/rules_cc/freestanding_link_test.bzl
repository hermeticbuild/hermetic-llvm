"""Check the real freestanding link even when empty archives satisfy unwanted -l flags."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")

def _freestanding_link_test_impl(ctx):
    env = analysistest.begin(ctx)
    [link] = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    for flag in ["-lpthread", "-ldl"]:
        if flag in link.argv:
            fail("{}: unexpected {} on a freestanding link".format(ctx.label, flag))

    # Explicit -l options still need the staged libc directory.
    directory = ctx.attr.libc + "_library_search_directory"
    if not any([f.basename == directory and "-L" + f.path in link.argv for f in link.inputs.to_list()]):
        fail("{}: missing link input or -L for {}".format(ctx.label, directory))
    return analysistest.end(env)

def _freestanding_link_test(libc, platform):
    return analysistest.make(
        _freestanding_link_test_impl,
        attrs = {"libc": attr.string(default = libc)},
        config_settings = {"//command_line_option:platforms": [str(Label(platform))]},
    )

gnu_freestanding_link_test = _freestanding_link_test("glibc", "@llvm//platforms:linux_x86_64_gnu.2.17")
musl_freestanding_link_test = _freestanding_link_test("musl", "@llvm//platforms:linux_x86_64_musl")
