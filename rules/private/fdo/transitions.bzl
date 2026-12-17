"""Bazel configurations for profile training and optimization."""

load("@bazel_features//:features.bzl", "bazel_features")

visibility("private")

_MODE = "//command_line_option:compilation_mode"
_PROFILE = "//command_line_option:fdo_profile"
_GENERATE = "//command_line_option:fdo_instrument"

_CS_PROFILE = "//command_line_option:cs_fdo_profile"
_CS_GENERATE = "//command_line_option:cs_fdo_instrument"
_INSTRUMENTATION = "//config:fdo_instrumentation"
_ORDER_FILE = "//config:order_file"

_FDO_OPTIONS = [
    _PROFILE,
    _GENERATE,
    "//command_line_option:fdo_optimize",
    _CS_PROFILE,
    _CS_GENERATE,
    "//command_line_option:cs_fdo_absolute_path",
    "//command_line_option:xbinary_fdo",
]
_COVERAGE = "//command_line_option:collect_code_coverage"
_CONFLICTS = _FDO_OPTIONS + [_COVERAGE]

def _prepare_impl(settings, attr):
    for option in _CONFLICTS:
        if settings[option]:
            fail("Cannot combine an FDO wrapper with %s" % option)
    if attr.native_cs_profile and not bazel_features.cc.supports_starlarkified_toolchains:
        fail("Context-sensitive FDO requires Bazel 9 or later for native profile merging")

    # The instrumentation setting governs training. Supplied profiles carry
    # counts from an earlier build that may have used a different setting.
    if attr.context_sensitive and settings[_INSTRUMENTATION] != "ir":
        fail("Context-sensitive FDO training requires --@llvm//config:fdo_instrumentation=ir")
    return {_MODE: "opt"}

# Resolve select() on the wrapper's target in the same configuration as
# the collector. An outgoing transition runs too late to affect that choice.
prepare = transition(
    implementation = _prepare_impl,
    inputs = _CONFLICTS + [_INSTRUMENTATION],
    outputs = [_MODE],
)

# The final build consumes both profiles through the C++ toolchain when
# context-sensitive optimization is enabled.
optimize = transition(
    implementation = lambda settings, attr: {
        _PROFILE: attr.native_profile,
        _CS_PROFILE: attr.native_cs_profile,
    },
    inputs = [],
    outputs = [_PROFILE, _CS_PROFILE],
)

# A generated input must not depend on the profile or link order it produces.
_COLLECT = {option: None for option in _FDO_OPTIONS} | {
    _ORDER_FILE: Label("//config:no_order_file"),
}

collect = transition(
    implementation = lambda settings, attr: _COLLECT,
    inputs = [],
    outputs = _COLLECT.keys(),
)

# A standalone profile can be requested directly or through an instrumented
# or optimized program. Resolve the collector's select()s in opt in every case.
def _train_impl(settings, attr):
    if settings[_COVERAGE]:
        fail("Cannot combine FDO training with coverage")
    return _COLLECT | {
        _MODE: "opt",
        _INSTRUMENTATION: attr.instrumentation or settings[_INSTRUMENTATION],
    }

train = transition(
    implementation = _train_impl,
    inputs = [_COVERAGE, _INSTRUMENTATION],
    outputs = _COLLECT.keys() + [_MODE, _INSTRUMENTATION],
)

# The program and its shared library must use the same instrumentation.
def _instrument_impl(_settings, attr):
    if attr.native_base_profile:
        return {_PROFILE: attr.native_base_profile, _GENERATE: None, _CS_GENERATE: "."}
    return {_PROFILE: None, _GENERATE: ".", _CS_GENERATE: None}

instrument = transition(
    implementation = _instrument_impl,
    inputs = [],
    outputs = [_PROFILE, _GENERATE, _CS_GENERATE],
)
