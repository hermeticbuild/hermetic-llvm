"""Native source-runtime regression tests for Darwin sanitizer workarounds."""

load("@llvm_version//:version.bzl", "LLVM_VERSION_MAJOR")
load("@rules_cc//cc:cc_test.bzl", "cc_test")
load("@with_cfg.bzl", "with_cfg")

def _sanitized_test(asan, ubsan, linker):
    return with_cfg(cc_test).set(Label("//config:asan"), asan).set(Label("//config:ubsan"), ubsan).set(Label("//config:darwin_linker"), linker).build()

# with_cfg requires both generated rules to be bound at module scope.
# buildifier: disable=unused-variable
_asan, _asan_internal = _sanitized_test(True, False, "lld")

# buildifier: disable=unused-variable
_ubsan, _ubsan_internal = _sanitized_test(False, True, "apple")

# buildifier: disable=unused-variable
_both_apple, _both_apple_internal = _sanitized_test(True, True, "apple")

# buildifier: disable=unused-variable
_both_lld, _both_lld_internal = _sanitized_test(True, True, "lld")

def darwin_runtime_tests():
    for name, test, copts, runtime in [
        ("asan_exceptions", _asan, [], "asan"),
        ("ubsan_exceptions", _ubsan, ["-O0", "-fomit-frame-pointer"], "ubsan_standalone"),
        ("asan_ubsan_apple_exceptions", _both_apple, [], "asan"),
        ("asan_ubsan_lld_no_function", _both_lld, ["-fno-sanitize=function"], "asan"),
        ("asan_ubsan_lld_no_exceptions", _both_lld, ["-fno-exceptions"], "asan"),
    ]:
        test(
            name = name,
            srcs = ["native_test.cc"],
            copts = copts,
            local_defines = [
                "EXPECTED_LLVM_MAJOR=" + LLVM_VERSION_MAJOR,
                "EXPECTED_ASAN=" + ("1" if runtime == "asan" else "0"),
                "EXPECTED_UBSAN=" + ("0" if test == _asan else "1"),
                "EXPECTED_FUNCTION=" + ("0" if test == _asan or "-fno-sanitize=function" in copts else "1"),
                "EXPECTED_EXCEPTIONS=" + ("0" if "-fno-exceptions" in copts else "1"),
            ],
            dynamic_deps = ["//runtimes/compiler-rt:clang_rt." + runtime + ".shared"],
            target_compatible_with = ["@platforms//os:macos"],
        )
