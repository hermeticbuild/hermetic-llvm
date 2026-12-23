"""Empty archives can hide unwanted library requests on a freestanding link."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")

def _is_library(arg):
    if arg.startswith("-"):
        return arg.startswith(("-l", "--library=")) or arg == "--library"
    name = arg.rsplit("/", 1)[-1]
    return name.endswith((".a", ".so")) or ".so." in name

def _static_link(env):
    [link] = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    asserts.true(env, "-static" in link.argv)
    asserts.false(env, any(["dynamic-linker" in arg for arg in link.argv]))
    return link

def _freestanding_link_test_impl(ctx):
    env = analysistest.begin(ctx)
    for arg in _static_link(env).argv:
        flags = arg[4:].split(",") if arg.startswith("-Wl,") else [arg]
        if any([_is_library(flag) for flag in flags]):
            fail("{}: unexpected library on a freestanding link: {}".format(ctx.label, arg))
    return analysistest.end(env)

gnu_freestanding_link_test = analysistest.make(
    _freestanding_link_test_impl,
    config_settings = {"//command_line_option:platforms": [str(Label("@llvm//platforms:linux_x86_64_gnu.2.17"))]},
)

_DYNAMIC_MUSL = {
    "//command_line_option:platforms": [str(Label("@llvm//platforms:linux_x86_64_musl"))],
    str(Label("@llvm//config:musl_linkage")): "dynamic",
    str(Label("@llvm//config:musl_dynamic_linker")): "/custom/ld.so",
    str(Label("@llvm//config:msan")): False,
}

musl_freestanding_link_test = analysistest.make(
    _freestanding_link_test_impl,
    config_settings = _DYNAMIC_MUSL,
)

def _fully_static_test_impl(ctx):
    env = analysistest.begin(ctx)
    _static_link(env)
    return analysistest.end(env)

musl_fully_static_test = analysistest.make(
    _fully_static_test_impl,
    config_settings = _DYNAMIC_MUSL,
)

def _static_msan_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "msan_requires_dynamic_musl")
    return analysistest.end(env)

musl_fully_static_msan_test = analysistest.make(
    _static_msan_test_impl,
    expect_failure = True,
    config_settings = _DYNAMIC_MUSL | {str(Label("@llvm//config:msan")): True},
)
