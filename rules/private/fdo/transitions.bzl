"""Configure training rounds and final profile use."""

load("@bazel_features//:features.bzl", "bazel_features")

visibility("private")

_MODE = "//command_line_option:compilation_mode"
_PROFILE = "//command_line_option:fdo_profile"
_GENERATE = "//command_line_option:fdo_instrument"

_CS_PROFILE = "//command_line_option:cs_fdo_profile"
_CS_GENERATE = "//command_line_option:cs_fdo_instrument"
_INSTRUMENTATION = "//config:fdo_instrumentation"
_ORDER_FILE = "//config:order_file"

_CONFLICTS = [
    _PROFILE,
    _GENERATE,
    "//command_line_option:fdo_optimize",
    _CS_PROFILE,
    _CS_GENERATE,
    "//command_line_option:cs_fdo_absolute_path",
    "//command_line_option:xbinary_fdo",
    "//command_line_option:collect_code_coverage",
]

def _prepare_impl(settings, attr):
    for option in _CONFLICTS:
        if settings[option]:
            fail("Cannot combine an FDO wrapper with %s" % option)
    if attr.cs_profile:
        if not bazel_features.cc.supports_starlarkified_toolchains:
            fail("Context-sensitive FDO requires Bazel 9 or later for native profile merging")
        if settings[_INSTRUMENTATION] != "ir":
            fail("Context-sensitive FDO requires --@llvm//config:fdo_instrumentation=ir")
    return {_MODE: "opt"}

# Resolve select() on the wrapper's target in the same configuration as
# the collector. An outgoing transition runs too late to affect that choice.
prepare = transition(
    implementation = _prepare_impl,
    inputs = _CONFLICTS + [_INSTRUMENTATION],
    outputs = [_MODE],
)

optimize = transition(
    implementation = lambda settings, attr: {_PROFILE: attr.profile, _CS_PROFILE: attr.cs_profile},
    inputs = [],
    outputs = [_PROFILE, _CS_PROFILE],
)

# Training must not depend on the profile or link order it produces.
# Clear both before resolving the producer's toolchain.
collect = transition(
    implementation = lambda settings, attr: {
        _PROFILE: None,
        _CS_PROFILE: None,
        _CS_GENERATE: None,
        _ORDER_FILE: Label("//config:no_order_file"),
    },
    inputs = [],
    outputs = [_PROFILE, _CS_PROFILE, _CS_GENERATE, _ORDER_FILE],
)

def _instrument_impl(_settings, attr):
    if attr.base_profile:
        return {_PROFILE: attr.base_profile, _GENERATE: None, _CS_GENERATE: "."}
    return {_PROFILE: None, _GENERATE: ".", _CS_GENERATE: None}

instrument = transition(
    implementation = _instrument_impl,
    inputs = [],
    outputs = [_PROFILE, _GENERATE, _CS_GENERATE],
)
