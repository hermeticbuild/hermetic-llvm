"""Check FatLTO flags on dynamic tests, shared libraries and sanitizer builds."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")

visibility("private")

def _check_flags(env, action, expected):
    for flag in ["-flto=full", "-ffat-lto-objects"]:
        asserts.equals(env, expected, flag in action.argv, "%s on %s" % (flag, action.outputs.to_list()[0].short_path))

def _dynamic_test_impl(ctx):
    env = analysistest.begin(ctx)
    links = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    asserts.equals(env, 2, len(links))
    for link in links:
        _check_flags(env, link, False)
    return analysistest.end(env)

def _shared_release_test_impl(ctx):
    env = analysistest.begin(ctx)
    [link] = [a for a in analysistest.target_actions(env) if a.mnemonic == "CppLink"]
    _check_flags(env, link, True)
    return analysistest.end(env)

def _sanitizer_test_impl(ctx):
    env = analysistest.begin(ctx)
    for mnemonic in ["CppCompile", "CppLink"]:
        [action] = [a for a in analysistest.target_actions(env) if a.mnemonic == mnemonic]
        asserts.true(env, "-fsanitize=" + ctx.attr.sanitizer in action.argv)
        _check_flags(env, action, False)
    return analysistest.end(env)

_PLATFORM = {"//command_line_option:platforms": [str(Label(":linux_fat_lto"))]}

_dynamic_test = analysistest.make(
    _dynamic_test_impl,
    config_settings = _PLATFORM | {"//command_line_option:dynamic_mode": "default"},
)

_shared_release_test = analysistest.make(_shared_release_test_impl, config_settings = _PLATFORM)

def _sanitizer_test(setting, sanitizer):
    return analysistest.make(
        _sanitizer_test_impl,
        attrs = {"sanitizer": attr.string(default = sanitizer)},
        config_settings = _PLATFORM | {str(Label("@llvm//config:" + setting)): True},
    )

_asan_test = _sanitizer_test("asan", "address")
_dfsan_test = _sanitizer_test("dfsan", "dataflow")
_msan_test = _sanitizer_test("msan", "memory")
_tsan_test = _sanitizer_test("tsan", "thread")

def fat_lto_action_tests():
    for name, test, target in [
        ("dynamic_link", _dynamic_test, ":dynamic_test"),
        ("shared_release", _shared_release_test, ":shared_release"),
        ("asan", _asan_test, ":sanitizer_probe"),
        ("dfsan", _dfsan_test, ":sanitizer_probe"),
        ("msan", _msan_test, ":sanitizer_probe"),
        ("tsan", _tsan_test, ":sanitizer_probe"),
    ]:
        test(
            name = name + "_actions_test",
            size = "small",
            tags = ["analysis"],
            target_under_test = target,
        )
