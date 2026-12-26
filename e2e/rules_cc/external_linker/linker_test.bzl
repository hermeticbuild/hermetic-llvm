"""Check Clang's linker selection without executing the stand-in linker."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")

def _linker_test_impl(ctx):
    env = analysistest.begin(ctx)
    [link] = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    paths = [arg.removeprefix("--ld-path=") for arg in link.argv if arg.startswith("--ld-path=")]
    if ctx.attr.expect_external:
        if len(paths) != 1 or not paths[0].endswith(("/external_linker/linker", "/external_linker/linker.exe")):
            fail("Expected the configured linker, got %s" % paths)
    elif paths or "-fuse-ld=lld" not in link.argv:
        fail("Expected the built-in linker, got %s" % link.argv)
    return analysistest.end(env)

def _linker_test(enabled, cfi = False):
    return analysistest.make(
        _linker_test_impl,
        attrs = {"expect_external": attr.bool()},
        config_settings = {
            "//command_line_option:platforms": [str(Label("@llvm//platforms:linux_x86_64_gnu.2.28"))],
            str(Label("//external_linker:enabled")): enabled,
            str(Label("@llvm//config:cfi")): cfi,
        },
    )

external_linker_test = _linker_test(True)
default_linker_test = _linker_test(False)
cfi_linker_test = _linker_test(True, cfi = True)
