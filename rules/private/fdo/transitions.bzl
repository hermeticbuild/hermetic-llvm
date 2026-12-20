"""Bazel configurations for profile training and optimization."""

load("@bazel_features//:features.bzl", "bazel_features")

visibility("private")

_MODE = "//command_line_option:compilation_mode"
_PROFILE = "//command_line_option:fdo_profile"
_GENERATE = "//command_line_option:fdo_instrument"

_CS_PROFILE = "//command_line_option:cs_fdo_profile"
_CS_GENERATE = "//command_line_option:cs_fdo_instrument"
_INSTRUMENTATION = "//config:fdo_instrumentation"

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
    if attr.context_sensitive and not bazel_features.cc.supports_starlarkified_toolchains:
        fail("Context-sensitive FDO requires Bazel 9 or later for native profile merging")

    # The instrumentation setting governs training. Supplied profiles carry
    # counts from an earlier build that may have used a different setting.
    if attr.context_sensitive and settings[_INSTRUMENTATION] != "ir":
        fail("Context-sensitive FDO training requires --@llvm//config:fdo_instrumentation=ir")

    return {_MODE: settings.get(_MODE, "opt")}

# Resolve select() on the wrapper's target in the same configuration as
# the collector. An outgoing transition runs too late to affect that choice.
prepare = transition(
    implementation = _prepare_impl,
    inputs = _CONFLICTS + [_INSTRUMENTATION],
    outputs = [_MODE],
)

# Preserve the caller's mode so the library can check it before forwarding
# an optimized DSO. A binary has no consumer on the other side of an ABI.
prepare_library = transition(
    implementation = _prepare_impl,
    inputs = _CONFLICTS + [_INSTRUMENTATION, _MODE],
    outputs = [_MODE],
)

# Identical supplied profiles should give a shared dependency the same
# configuration, regardless of which wrapper requested it.
_BASE_INPUT = "//rules/private/fdo:base_input"
_CS_INPUT = "//rules/private/fdo:cs_input"
_UNUSED = Label("//rules/private/fdo:unused")
_INPUTS = {_BASE_INPUT: _UNUSED, _CS_INPUT: _UNUSED}

def _selected_inputs(_settings, attr):
    if attr.native_profile:
        return _INPUTS
    return {_BASE_INPUT: attr.profdata, _CS_INPUT: attr.cs_profdata or _UNUSED}

# An arbitrary producer (e.g. genrule) may have no incoming transition.
# Resolve its output in the same configuration as the native adapter.
selected_inputs = transition(
    implementation = _selected_inputs,
    inputs = [],
    outputs = _INPUTS.keys(),
)

def _optimize_impl(settings, attr):
    if attr.cs_profdata and not bazel_features.cc.supports_starlarkified_toolchains:
        fail("Context-sensitive FDO requires Bazel 9 or later for native profile merging")
    if attr.native_profile:
        return _INPUTS | {
            _PROFILE: attr.native_profile,
            _CS_PROFILE: attr.native_cs_profile,
        }
    return _selected_inputs(settings, attr) | {
        _PROFILE: Label("//rules/private/fdo:base_adapter"),
        _CS_PROFILE: Label("//rules/private/fdo:cs_adapter") if attr.cs_profdata else None,
    }

optimize = transition(
    implementation = _optimize_impl,
    inputs = [],
    outputs = [_PROFILE, _CS_PROFILE] + _INPUTS.keys(),
)

# Clear profile use and instrumentation before resolving the producer's toolchain.
_COLLECT = {option: None for option in _FDO_OPTIONS}

collect = transition(
    implementation = lambda settings, attr: _COLLECT,
    inputs = [],
    outputs = _FDO_OPTIONS,
)

# A standalone profile can be requested directly or through an instrumented
# or optimized program. Resolve the collector's select()s in opt in every case.
def _train_impl(settings, attr):
    if settings[_COVERAGE]:
        fail("Cannot combine FDO training with coverage")
    return _COLLECT | _INPUTS | {
        _MODE: "opt",
        _INSTRUMENTATION: attr.instrumentation or settings[_INSTRUMENTATION],
    }

train = transition(
    implementation = _train_impl,
    inputs = [_COVERAGE, _INSTRUMENTATION],
    outputs = _FDO_OPTIONS + _INPUTS.keys() + [_MODE, _INSTRUMENTATION],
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
