"""Empty archives can hide unwanted library requests on a freestanding link."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")

def _is_library(arg):
    if arg.startswith("-"):
        return arg.startswith(("-l", "--library=")) or arg == "--library"
    name = arg.rsplit("/", 1)[-1]
    return name.endswith((".a", ".so")) or ".so." in name

def _freestanding_link_test_impl(ctx):
    env = analysistest.begin(ctx)
    [link] = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    for arg in link.argv:
        flags = arg[4:].split(",") if arg.startswith("-Wl,") else [arg]
        if any([_is_library(flag) for flag in flags]):
            fail("{}: unexpected library on a freestanding link: {}".format(ctx.label, arg))
    return analysistest.end(env)

def _freestanding_link_test(platform):
    return analysistest.make(
        _freestanding_link_test_impl,
        config_settings = {"//command_line_option:platforms": [str(Label(platform))]},
    )

gnu_freestanding_link_test = _freestanding_link_test("@llvm//platforms:linux_x86_64_gnu.2.17")
musl_freestanding_link_test = _freestanding_link_test("@llvm//platforms:linux_x86_64_musl")
