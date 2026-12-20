"""Checks that glibc sources search their own include directories with -I, root last."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")

_GlibcCompilesInfo = provider(
    doc = "Command lines of the glibc compiles under a target.",
    fields = {"compiles": "depset of (repository root, argv) tuples"},
)

# fstat64.c includes bits/stat.h, which exists both at the root of the glibc
# sources (generic layout) and under sysdeps (the real one). Before 2.28,
# init.c includes <_G_config.h> or <stdio.h>, which reach bits/wordsize.h.
_SOURCES = ["/io/fstat64.c", "/csu/init.c"]

_ATTRS = ["actual", "deps", "src", "srcs"]

def _as_list(value):
    if value == None:
        return []
    if type(value) == "list":
        return value
    return [value]

def _glibc_compiles_impl(target, ctx):
    own = [
        (target.label.workspace_root, tuple(action.argv))
        for action in target.actions
        if action.mnemonic == "CppCompile" and any([arg.endswith(source) for arg in action.argv for source in _SOURCES])
    ]
    transitive = [
        dep[_GlibcCompilesInfo].compiles
        for attr in _ATTRS
        for dep in _as_list(getattr(ctx.rule.attr, attr, None))
        if _GlibcCompilesInfo in dep
    ]
    return [_GlibcCompilesInfo(compiles = depset(own, transitive = transitive))]

_glibc_compiles = aspect(
    implementation = _glibc_compiles_impl,
    attr_aspects = _ATTRS,
)

def _flag_values(argv, flag):
    values = []
    for index, arg in enumerate(argv):
        if arg == flag and index + 1 < len(argv):
            values.append(argv[index + 1])
        elif arg.startswith(flag) and arg != flag:
            values.append(arg[len(flag):])
    return values

def _glibc_include_order_test_impl(ctx):
    env = analysistest.begin(ctx)
    compiles = analysistest.target_under_test(env)[_GlibcCompilesInfo].compiles.to_list()
    asserts.true(env, compiles, "no compile of %s under the target" % " or ".join(_SOURCES))
    for root, argv in compiles:
        quoted = _flag_values(argv, "-I")
        system = _flag_values(argv, "-isystem")

        # The repository root holds the generic bits/ headers, so it must be
        # searched after include/ and sysdeps/, and none of them as -isystem,
        # which the compiler searches after every -I directory.
        own = [root + "/include", root + "/sysdeps/generic", root]
        for directory in own:
            asserts.true(env, directory in quoted, "%s is not searched with -I" % directory)
        for directory in own[:-1]:
            asserts.false(env, directory in system, "%s is searched with -isystem" % directory)
        if all([directory in quoted for directory in own]):
            asserts.equals(env, own, sorted(own, key = quoted.index))
    return analysistest.end(env)

def _make(platform):
    return analysistest.make(
        _glibc_include_order_test_impl,
        extra_target_under_test_aspects = [_glibc_compiles],
        # external_include_paths turns the include paths of external
        # repositories, like the glibc sources, into -isystem.
        config_settings = {
            "//command_line_option:features": ["external_include_paths"],
            "//command_line_option:platforms": str(Label(platform)),
        },
    )

glibc_include_order_x86_64_test = _make("//platforms:linux_x86_64")
glibc_include_order_aarch64_test = _make("//platforms:linux_aarch64")
glibc_include_order_x86_64_gnu_2_17_test = _make("//platforms:linux_x86_64_gnu.2.17")
