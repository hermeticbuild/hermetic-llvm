"""Configure the original target once for generation and once for profile use."""

visibility("private")

_MODE = "//command_line_option:compilation_mode"
_PROFILE = "//command_line_option:fdo_profile"
_GENERATE = "//command_line_option:fdo_instrument"

_CONFLICTS = [
    _PROFILE,
    _GENERATE,
    "//command_line_option:fdo_optimize",
    "//command_line_option:cs_fdo_profile",
    "//command_line_option:cs_fdo_instrument",
    "//command_line_option:cs_fdo_absolute_path",
    "//command_line_option:xbinary_fdo",
    "//command_line_option:collect_code_coverage",
]

def _prepare_impl(settings, _attr):
    for option in _CONFLICTS:
        if settings[option]:
            fail("Cannot combine workload optimization with %s" % option)
    return {_MODE: "opt"}

# Resolve select() on the wrapper's target in the same configuration as
# the collector. An outgoing transition runs too late to affect that choice.
prepare = transition(
    implementation = _prepare_impl,
    inputs = _CONFLICTS,
    outputs = [_MODE],
)

optimize = transition(
    implementation = lambda settings, attr: {_PROFILE: attr.profile},
    inputs = [],
    outputs = [_PROFILE],
)

# The toolchain's implicit profile dependency and the wrapper's output
# group must reach the same producer. Clear profile use before resolving
# any of its dependencies, including the program that will generate it.
collect = transition(
    implementation = lambda settings, attr: {_PROFILE: None},
    inputs = [],
    outputs = [_PROFILE],
)

instrument = transition(
    implementation = lambda settings, attr: {_GENERATE: "."},
    inputs = [],
    outputs = [_GENERATE],
)
