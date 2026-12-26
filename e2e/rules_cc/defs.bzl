load("@llvm//toolchain/features/msvc:validation.bzl", "validate_msvc_configuration")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_test.bzl", "cc_test")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@with_cfg.bzl", "with_cfg")

def assert_msvc_tuple_features():
    error = validate_msvc_configuration(
        disabled_features = [],
        enabled_features = ("tsan", "asan", "tsan"),
        is_legacy_msvcrt = False,
        is_libcxx = True,
        is_msvc_abi = True,
        unsupported_features = ["asan", "tsan"],
    )
    expected = "MSVC ABI Layer 1 does not support feature(s): asan, tsan"
    if error != expected:
        fail("expected %r, got %r" % (expected, error))

_EXTERNAL_INCLUDE_PATHS_GLIBC_PLATFORM = select({
    "@platforms//cpu:aarch64": [Label("@llvm//platforms:linux_aarch64_gnu.2.34")],
    "@platforms//cpu:x86_64": [Label("@llvm//platforms:linux_x86_64_gnu.2.34")],
    "//conditions:default": [],
})

_GLIBC_2_17_PLATFORM = select({
    "@platforms//cpu:aarch64": [Label("@llvm//platforms:linux_aarch64_gnu.2.17")],
    "@platforms//cpu:x86_64": [Label("@llvm//platforms:linux_x86_64_gnu.2.17")],
    "//conditions:default": [],
})

def _external_include_paths_glibc_headers_test_impl(ctx):
    for header in ctx.attr.glibc_start[CcInfo].compilation_context.direct_headers:
        if header.owner.name == "bits/errno.h":
            fail("{} declares bits/errno.h in hdrs".format(ctx.attr.glibc_start.label))

    executable = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(executable, "#!/usr/bin/env bash\n", is_executable = True)
    return [DefaultInfo(executable = executable)]

external_include_paths_glibc_headers_test = rule(
    implementation = _external_include_paths_glibc_headers_test_impl,
    attrs = {
        "glibc_start": attr.label(
            mandatory = True,
            providers = [CcInfo],
        ),
    },
    test = True,
)

external_include_paths_glibc_alias, _external_include_paths_glibc_alias_internal = with_cfg(
    native.alias,
    extra_providers = [CcInfo],
).set(
    "platforms",
    _EXTERNAL_INCLUDE_PATHS_GLIBC_PLATFORM,
).extend(
    "features",
    ["external_include_paths"],
).extend(
    "host_features",
    ["external_include_paths"],
).build()

# Wrap a with_cfg sanitizer cc_binary so it pulls in its macOS runtime
# automatically. On macOS the sanitizer runtime is a dylib and must be a
# dynamic_dep so it lands in runfiles with an @loader_path rpath and loads at
# run time; Linux links the static runtime, so nothing is added there. Callers
# never repeat the dynamic_dep per target.
def _with_macos_sanitizer_runtime(inner_binary, macos_runtime):
    def _macro(name, dynamic_deps = None, **kwargs):
        inner_binary(
            name = name,
            dynamic_deps = (dynamic_deps or []) + select({
                "@platforms//os:macos": [macos_runtime],
                "//conditions:default": [],
            }),
            **kwargs
        )

    return _macro

# buildifier: disable=unused-variable
_ubsan_cc_binary, _ubsan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:ubsan"),
    True,
).set(
    Label("@llvm//config:host_ubsan"),
    True,
).build()

ubsan_cc_binary = _with_macos_sanitizer_runtime(
    _ubsan_cc_binary,
    "@llvm//runtimes/compiler-rt:clang_rt.ubsan_standalone.shared",
)

cfi_cc_binary, _cfi_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:cfi"),
    True,
).set(
    Label("@llvm//config:host_cfi"),
    True,
).build()

msan_cc_binary, _msan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:msan"),
    True,
).set(
    Label("@llvm//config:host_msan"),
    True,
).build()

# The same positive MSan test must work with GCC's standard library, whose
# runtime boundary used to clear instrumentation. Keep host/target flags in
# sync because exec_test builds the binary in cfg=exec.
msan_libstdcxx_cc_binary, _msan_libstdcxx_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:msan"),
    True,
).set(
    Label("@llvm//config:host_msan"),
    True,
).set(
    "platforms",
    select({
        "@platforms//cpu:aarch64": [Label("//:linux_aarch64_libstdcxx")],
        "@platforms//cpu:x86_64": [Label("//:linux_x86_64_libstdcxx")],
        "//conditions:default": [],
    }),
).build()

dfsan_cc_binary, _dfsan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:dfsan"),
    True,
).set(
    Label("@llvm//config:host_dfsan"),
    True,
).build()

fission_cc_binary, _fission_cc_binary_internal = with_cfg(cc_binary).set(
    "compilation_mode",
    "dbg",
).set(
    "fission",
    ["dbg"],
).build()

asan_fission_cc_binary, _asan_fission_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:asan"),
    True,
).set(
    Label("@llvm//config:host_asan"),
    True,
).set(
    "compilation_mode",
    "dbg",
).set(
    "fission",
    ["dbg"],
).build()

nsan_cc_binary, _nsan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:nsan"),
    True,
).set(
    Label("@llvm//config:host_nsan"),
    True,
).build()

safestack_cc_binary, _safestack_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:safestack"),
    True,
).set(
    Label("@llvm//config:host_safestack"),
    True,
).build()

rtsan_cc_binary, _rtsan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:rtsan"),
    True,
).set(
    Label("@llvm//config:host_rtsan"),
    True,
).build()

tysan_cc_binary, _tysan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:tysan"),
    True,
).set(
    Label("@llvm//config:host_tysan"),
    True,
).build()

# buildifier: disable=unused-variable
_tsan_cc_binary, _tsan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:tsan"),
    True,
).set(
    Label("@llvm//config:host_tsan"),
    True,
).build()

tsan_cc_binary = _with_macos_sanitizer_runtime(
    _tsan_cc_binary,
    "@llvm//runtimes/compiler-rt:clang_rt.tsan.shared",
)

# buildifier: disable=unused-variable
_asan_cc_binary, _asan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:asan"),
    True,
).set(
    Label("@llvm//config:host_asan"),
    True,
).build()

asan_cc_binary = _with_macos_sanitizer_runtime(
    _asan_cc_binary,
    "@llvm//runtimes/compiler-rt:clang_rt.asan.shared",
)

# buildifier: disable=unused-variable
_lsan_cc_binary, _lsan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:lsan"),
    True,
).set(
    Label("@llvm//config:host_lsan"),
    True,
).build()

lsan_cc_binary = _with_macos_sanitizer_runtime(
    _lsan_cc_binary,
    "@llvm//runtimes/compiler-rt:clang_rt.lsan.shared",
)

xray_cc_binary, _xray_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:xray"),
    True,
).set(
    Label("@llvm//config:host_xray"),
    True,
).build()

# buildifier: disable=unused-variable
_fuzzer_cc_binary, _fuzzer_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:fuzzer"),
    True,
).set(
    Label("@llvm//config:ubsan"),
    True,
).set(
    Label("@llvm//config:host_fuzzer"),
    True,
).set(
    Label("@llvm//config:host_ubsan"),
    True,
).build()

fuzzer_cc_binary = _with_macos_sanitizer_runtime(
    _fuzzer_cc_binary,
    "@llvm//runtimes/compiler-rt:clang_rt.ubsan_standalone.shared",
)

# buildifier: disable=unused-variable
_fuzzer_asan_cc_binary, _fuzzer_asan_cc_binary_internal = with_cfg(cc_binary).set(
    Label("@llvm//config:fuzzer"),
    True,
).set(
    Label("@llvm//config:host_fuzzer"),
    True,
).set(
    Label("@llvm//config:asan"),
    True,
).set(
    Label("@llvm//config:host_asan"),
    True,
).build()

fuzzer_asan_cc_binary = _with_macos_sanitizer_runtime(
    _fuzzer_asan_cc_binary,
    "@llvm//runtimes/compiler-rt:clang_rt.asan.shared",
)

profile_cc_binary, _profile_cc_binary_internal = with_cfg(cc_binary).set(
    "fdo_instrument",
    ".",
).set(
    Label("@llvm//config:fdo_instrumentation"),
    "frontend",
).set(
    Label("@llvm//config:safestack"),
    select({
        "@platforms//os:linux": True,
        "//conditions:default": False,
    }),
).set(
    Label("@llvm//config:host_safestack"),
    select({
        "@platforms//os:linux": True,
        "//conditions:default": False,
    }),
).build()

fdo_instrument_cc_binary, _fdo_instrument_cc_binary_internal = with_cfg(cc_binary).set(
    "fdo_instrument",
    ".",
).build()

cs_fdo_instrument_cc_binary, _cs_fdo_instrument_cc_binary_internal = with_cfg(cc_binary).set(
    "cs_fdo_instrument",
    ".",
).set(
    "compilation_mode",
    "opt",
).build()

opt_binary, _opt_binary_internal = with_cfg(cc_binary).set(
    "compilation_mode",
    "opt",
).build()

glibc_2_17_cc_test, _glibc_2_17_cc_test_internal = with_cfg(cc_test).set(
    "platforms",
    _GLIBC_2_17_PLATFORM,
).build()

musl_cc_test, _musl_cc_test_internal = with_cfg(cc_test).set(
    "platforms",
    select({
        "@platforms//cpu:aarch64": [Label("@llvm//platforms:linux_aarch64_musl")],
        "@platforms//cpu:x86_64": [Label("@llvm//platforms:linux_x86_64_musl")],
        "//conditions:default": [],
    }),
).build()

# opt enables _FORTIFY_SOURCE, whose glibc wrappers are under test.
glibc_2_17_opt_cc_test, _glibc_2_17_opt_cc_test_internal = with_cfg(cc_test).set(
    "platforms",
    _GLIBC_2_17_PLATFORM,
).set(
    "compilation_mode",
    "opt",
).build()

# Sanitizer cc_test variants. cc_test links dynamically, so on macOS the
# sanitizer runtime dylib is supplied by the toolchain (dynamic_runtime_lib +
# the runtime_library_search_directories feature) -- no dynamic_deps needed
# here, unlike the cc_binary macros. These only apply the sanitizer settings.
ubsan_cc_test, _ubsan_cc_test_internal = with_cfg(cc_test).set(
    Label("@llvm//config:ubsan"),
    True,
).set(
    Label("@llvm//config:host_ubsan"),
    True,
).build()

asan_cc_test, _asan_cc_test_internal = with_cfg(cc_test).set(
    Label("@llvm//config:asan"),
    True,
).set(
    Label("@llvm//config:host_asan"),
    True,
).build()

asan_filegroup, _asan_filegroup_internal = with_cfg(native.filegroup).set(
    Label("@llvm//config:asan"),
    True,
).build()

def _instrumented_libstdcxx_filegroup(sanitizer):
    return with_cfg(native.filegroup).set(
        Label("@llvm//config:" + sanitizer),
        True,
    ).set(
        "platforms",
        select({
            "@platforms//cpu:aarch64": [Label("//:linux_aarch64_libstdcxx")],
            "@platforms//cpu:x86_64": [Label("//:linux_x86_64_libstdcxx")],
            "//conditions:default": [],
        }),
    ).build()

asan_libstdcxx_filegroup, _asan_libstdcxx_filegroup_internal = _instrumented_libstdcxx_filegroup("asan")
msan_libstdcxx_filegroup, _msan_libstdcxx_filegroup_internal = _instrumented_libstdcxx_filegroup("msan")

lsan_cc_test, _lsan_cc_test_internal = with_cfg(cc_test).set(
    Label("@llvm//config:lsan"),
    True,
).set(
    Label("@llvm//config:host_lsan"),
    True,
).build()
