"""Tests that the target and the exec consumers of a platform share each runtime, built like its consumer."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@with_cfg.bzl", "with_cfg")
load("//toolchain/runtimes:runtime_configuration.bzl", "runtime_target")
load("//toolchain/runtimes:with_cfg_runtimes_common.bzl", "CXX_STDLIB_INHERITED_SANITIZERS", "configure_builder_for_runtimes")

def _bin_dir_probe_impl(ctx):
    out = ctx.actions.declare_file(ctx.label.name + ".txt")
    ctx.actions.write(out, "")
    return [DefaultInfo(files = depset([out]))]

bin_dir_probe = rule(
    implementation = _bin_dir_probe_impl,
)

# buildifier: disable=unused-variable
_runtime_bin_dir_probe, _runtime_bin_dir_probe_internal = configure_builder_for_runtimes(
    with_cfg(bin_dir_probe),
    "stage0",
).build()

runtime_bin_dir_probe = runtime_target(_runtime_bin_dir_probe)

ConsumerRootsInfo = provider(
    doc = "Output roots of the runtimes reached from a target and an exec consumer.",
    fields = ["exec", "target"],
)

def _roots(targets):
    return sorted({
        file.root.path: None
        for target in targets
        for file in target[DefaultInfo].files.to_list()
    }.keys())

def _consumer_roots_impl(ctx):
    return [ConsumerRootsInfo(
        exec = _roots(ctx.attr.exec_runtimes),
        target = _roots(ctx.attr.runtimes),
    )]

_consumer_roots = rule(
    implementation = _consumer_roots_impl,
    attrs = {
        "exec_runtimes": attr.label_list(cfg = "exec"),
        "runtimes": attr.label_list(),
    },
)

def consumer_roots(name, runtimes, **kwargs):
    """Reaches `runtimes` from the target and the exec configuration."""
    _consumer_roots(
        name = name,
        exec_runtimes = runtimes,
        runtimes = runtimes,
        **kwargs
    )

def _runtime_consumers_test_impl(ctx):
    env = analysistest.begin(ctx)
    roots = analysistest.target_under_test(env)[ConsumerRootsInfo]
    asserts.true(env, len(roots.target) > 0, "no runtime outputs")
    asserts.equals(env, roots.target, roots.exec)
    return analysistest.end(env)

# Drop extra execution platforms (`--config remote` adds the RBE platform) so the
# exec configuration resolves to the same platform as the target one. Runtimes
# follow the compilation mode of their consumer, so both consumers use one.
runtime_consumers_test = analysistest.make(
    _runtime_consumers_test_impl,
    config_settings = {
        "//command_line_option:compilation_mode": "opt",
        "//command_line_option:extra_execution_platforms": [],
        "//command_line_option:host_compilation_mode": "opt",
    },
)

def _xcode_variants_impl(_settings, _attr):
    return {
        "custom": {
            "//command_line_option:xcode_version": "26.0",
            "//command_line_option:xcode_version_config": str(Label("//tests/runtime_consumers:xcodes")),
        },
        "default": {
            "//command_line_option:xcode_version": None,
            "//command_line_option:xcode_version_config": str(Label("@bazel_tools//tools/cpp:host_xcodes")),
        },
    }

_xcode_variants = transition(
    implementation = _xcode_variants_impl,
    inputs = [],
    outputs = [
        "//command_line_option:xcode_version",
        "//command_line_option:xcode_version_config",
    ],
)

def _mingw_crt_variants_impl(_settings, _attr):
    platforms = [str(Label("//platforms:windows_x86_64"))]
    return {
        name: {
            "//command_line_option:features": features,
            "//command_line_option:platforms": platforms,
        }
        for name, features in {
            "default": [],
            "dynamic": ["dynamic_link_msvcrt"],
            "static": ["-dynamic_link_msvcrt", "static_link_msvcrt"],
        }.items()
    }

_mingw_crt_variants = transition(
    implementation = _mingw_crt_variants_impl,
    inputs = [],
    outputs = [
        "//command_line_option:features",
        "//command_line_option:platforms",
    ],
)

VariantRootsInfo = provider(
    doc = "Output roots of a runtime, by the variant of the consumer that reaches it.",
    fields = ["roots"],
)

def _variant_roots_impl(ctx):
    return [VariantRootsInfo(roots = {
        variant: _roots([target])
        for variant, target in ctx.split_attr.runtime.items()
    })]

xcode_variant_roots = rule(
    implementation = _variant_roots_impl,
    attrs = {"runtime": attr.label(cfg = _xcode_variants)},
)

mingw_crt_variant_roots = rule(
    implementation = _variant_roots_impl,
    attrs = {"runtime": attr.label(cfg = _mingw_crt_variants)},
)

def _shared_runtime_test_impl(ctx):
    env = analysistest.begin(ctx)
    roots = analysistest.target_under_test(env)[VariantRootsInfo].roots

    # Bazel keeps only the first of the variants that reach the runtime in the
    # same configuration, so a shared runtime can leave any one of the keys.
    shared_roots = roots.values()[0]
    for variant, variant_roots in roots.items():
        asserts.true(env, len(variant_roots) > 0, "no runtime outputs for " + variant)
        asserts.equals(env, shared_roots, variant_roots, variant)
    return analysistest.end(env)

shared_runtime_test = analysistest.make(_shared_runtime_test_impl)

def _config_probe_impl(ctx):
    # The runtime wrappers forward only files, so each observed setting is a
    # file name.
    facts = [
        "compilation_mode=" + ctx.var["COMPILATION_MODE"],
        "crt=" + ctx.attr.crt,
        "macos_minimum_os=" + str(ctx.fragments.apple.macos_minimum_os_flag),
        "windows_msvc=" + ctx.attr.windows_msvc,
    ] + ["feature=" + feature for feature in ctx.features] + ["sanitizer=" + sanitizer for sanitizer in ctx.attr.sanitizers]
    outs = []
    for fact in facts:
        out = ctx.actions.declare_file("{}/{}".format(ctx.label.name, fact))
        ctx.actions.write(out, "")
        outs.append(out)
    return [DefaultInfo(files = depset(outs))]

_config_probe = rule(
    implementation = _config_probe_impl,
    fragments = ["apple"],
    attrs = {
        "crt": attr.string(mandatory = True),
        "sanitizers": attr.string_list(),
        "windows_msvc": attr.string(mandatory = True),
    },
)

# buildifier: disable=unused-variable
_runtime_config_probe, _runtime_config_probe_internal = configure_builder_for_runtimes(
    with_cfg(_config_probe),
    "stage1",
    inherit_sanitizers = CXX_STDLIB_INHERITED_SANITIZERS,
).build()

_runtime_config_probe_target = runtime_target(_runtime_config_probe)

def runtime_config_probe(name, **kwargs):
    """A runtime that reports the MSVC CRT, compilation mode, features and sanitizers it is built with."""
    _runtime_config_probe_target(
        name = name,
        # The same selects that pick the CRT flags of the MSVC toolchain.
        crt = select({
            Label("//toolchain/features/msvc:static_debug_crt_config"): "static_debug",
            Label("//toolchain/features/msvc:static_crt_config"): "static",
            Label("//toolchain/features/msvc:debug_crt_config"): "dynamic_debug",
            "//conditions:default": "dynamic",
        }),
        sanitizers = select({
            Label("//config:asan_enabled"): ["asan"],
            "//conditions:default": [],
        }),
        windows_msvc = select({
            Label("//constraints/windows/abi:msvc"): "true",
            "//conditions:default": "false",
        }),
        **kwargs
    )

def _facts(env):
    files = analysistest.target_under_test(env)[DefaultInfo].files.to_list()
    return {file.basename: None for file in files}

def _assert_facts(env, present, absent = []):
    facts = _facts(env)
    for fact in present:
        asserts.true(env, fact in facts, "{} not in {}".format(fact, sorted(facts)))
    for fact in absent:
        asserts.false(env, fact in facts, "{} in {}".format(fact, sorted(facts)))

def _runtime_msvc_crt_test_impl(ctx):
    env = analysistest.begin(ctx)
    _assert_facts(env, ["crt=static", "windows_msvc=true"])
    return analysistest.end(env)

runtime_msvc_crt_test = analysistest.make(
    _runtime_msvc_crt_test_impl,
    config_settings = {
        "//command_line_option:features": ["-dynamic_link_msvcrt", "static_link_msvcrt"],
        "//command_line_option:platforms": [str(Label("//platforms:windows_x86_64_msvc"))],
    },
)

# Consumers without the MSVC ABI do not read the MSVC CRT, so they share a runtime
# whichever CRT they carry.
def _runtime_other_os_msvc_crt_test_impl(ctx):
    env = analysistest.begin(ctx)
    _assert_facts(env, ["crt=dynamic"], ["feature=static_link_msvcrt"])
    return analysistest.end(env)

runtime_other_os_msvc_crt_test = analysistest.make(
    _runtime_other_os_msvc_crt_test_impl,
    config_settings = {
        "//command_line_option:features": ["-dynamic_link_msvcrt", "static_link_msvcrt"],
        "//command_line_option:platforms": [str(Label("//platforms:linux_x86_64"))],
    },
)

def _runtime_macos_minimum_os_test_impl(ctx):
    env = analysistest.begin(ctx)
    _assert_facts(env, ["macos_minimum_os=14.0"])
    return analysistest.end(env)

runtime_macos_minimum_os_test = analysistest.make(
    _runtime_macos_minimum_os_test_impl,
    config_settings = {
        "//command_line_option:macos_minimum_os": "14.0",
        "//command_line_option:platforms": [str(Label("//platforms:macos_aarch64"))],
    },
)

# Consumers of other OSes do not read the macOS minimum either.
def _runtime_other_os_macos_minimum_os_test_impl(ctx):
    env = analysistest.begin(ctx)
    _assert_facts(env, ["macos_minimum_os=None"])
    return analysistest.end(env)

runtime_other_os_macos_minimum_os_test = analysistest.make(
    _runtime_other_os_macos_minimum_os_test_impl,
    config_settings = {
        "//command_line_option:macos_minimum_os": "14.0",
        "//command_line_option:platforms": [str(Label("//platforms:linux_x86_64"))],
    },
)

# The exec transition takes --host_compilation_mode (opt), but MSVC user code
# under -c dbg links the debug CRT, so its runtimes must build in dbg too.
def _runtime_msvc_debug_crt_test_impl(ctx):
    env = analysistest.begin(ctx)
    _assert_facts(env, ["compilation_mode=dbg", "crt=dynamic_debug", "windows_msvc=true"])
    return analysistest.end(env)

runtime_msvc_debug_crt_test = analysistest.make(
    _runtime_msvc_debug_crt_test_impl,
    config_settings = {
        "//command_line_option:compilation_mode": "dbg",
        "//command_line_option:host_compilation_mode": "opt",
        "//command_line_option:platforms": [str(Label("//platforms:windows_x86_64_msvc"))],
    },
)

# The exec transition swaps --features for --host_features. The runtimes get
# the features of their consumer, and the host ones stay with the exec tools.
def _runtime_features_test_impl(ctx):
    env = analysistest.begin(ctx)
    _assert_facts(env, ["feature=thin_lto"], ["feature=host_only"])
    return analysistest.end(env)

runtime_features_test = analysistest.make(
    _runtime_features_test_impl,
    config_settings = {
        "//command_line_option:features": ["thin_lto"],
        "//command_line_option:host_features": ["host_only"],
    },
)

# Sanitizers travel with the consumer, not as flags of their own across the
# exec transition.
def _runtime_sanitizer_test_impl(ctx):
    env = analysistest.begin(ctx)
    _assert_facts(env, ["sanitizer=asan"])
    return analysistest.end(env)

runtime_sanitizer_test = analysistest.make(
    _runtime_sanitizer_test_impl,
    config_settings = {
        str(Label("//config:asan")): True,
    },
)
