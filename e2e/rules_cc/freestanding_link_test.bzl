"""Empty archives can hide unwanted library requests on a freestanding link."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")

def _is_library(arg):
    if arg.startswith("-"):
        return arg.startswith(("-l", "--library=")) or arg == "--library"
    name = arg.rsplit("/", 1)[-1]
    return name.endswith((".a", ".so")) or ".so." in name

def _freestanding_link_test_impl(ctx):
    env = analysistest.begin(ctx)
    [link] = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    asserts.true(env, "-static" in link.argv)
    asserts.false(env, any(["dynamic-linker" in arg for arg in link.argv]))
    for arg in link.argv:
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

def _pie_test_impl(ctx):
    env = analysistest.begin(ctx)
    [link] = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    modes = ["-pie", "-no-pie", "-static", "-static-pie"]
    asserts.equals(env, [ctx.attr.expected], [arg for arg in link.argv if arg in modes])
    dynamic = ctx.attr.expected in ["-pie", "-no-pie"]
    asserts.equals(env, dynamic, "/custom/ld.so" in link.argv)
    asserts.equals(env, dynamic, "--dynamic-linker" in link.argv)
    return analysistest.end(env)

def _pie_test(pie):
    return analysistest.make(
        _pie_test_impl,
        attrs = {"expected": attr.string()},
        config_settings = _DYNAMIC_MUSL | {
            "//command_line_option:platforms": [str(Label(":musl_pie_" + pie))],
        },
    )

_pie_on_test = _pie_test("on")
_pie_off_test = _pie_test("off")

def musl_pie_tests():
    for pie in ["on", "off"]:
        native.platform(
            name = "musl_pie_" + pie,
            parents = ["@llvm//platforms:linux_x86_64_musl"],
            constraint_values = ["@llvm//constraints/pie:" + pie],
        )
    for test, name, target, flag in [
        (_pie_on_test, "musl_dynamic_pie_test", ":main_default", "-pie"),
        (_pie_off_test, "musl_dynamic_no_pie_test", ":main_default", "-no-pie"),
        (_pie_on_test, "musl_fully_static_pie_test", ":main_fully_static", "-static-pie"),
        (_pie_off_test, "musl_fully_static_test", ":main_fully_static", "-static"),
    ]:
        test(name = name, tags = ["analysis"], target_under_test = target, expected = flag)

def _static_msan_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "msan_requires_dynamic_musl")
    return analysistest.end(env)

musl_fully_static_msan_test = analysistest.make(
    _static_msan_test_impl,
    expect_failure = True,
    config_settings = _DYNAMIC_MUSL | {str(Label("@llvm//config:msan")): True},
)
