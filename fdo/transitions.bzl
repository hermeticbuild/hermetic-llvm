"""Configure the original target once for generation and once for profile use."""

_MODE = "//command_line_option:compilation_mode"
_PROFILE = "//command_line_option:fdo_profile"
_GENERATE = "//command_line_option:fdo_instrument"
_FEATURES = "//command_line_option:features"

_CONFLICTS = [
    _PROFILE,
    _GENERATE,
    "//command_line_option:fdo_optimize",
    "//command_line_option:cs_fdo_profile",
    "//command_line_option:cs_fdo_instrument",
    "//command_line_option:cs_fdo_absolute_path",
    "//command_line_option:xbinary_fdo",
    "//command_line_option:collect_code_coverage",
    "//config:profile",
    "//config:host_profile",
]

def _optimize_impl(settings, attr):
    for option in _CONFLICTS:
        if settings[option]:
            fail("Cannot combine workload optimization with %s" % option)
    for feature in ["-fdo_optimize", "-fdo_instrument"]:
        if feature in settings[_FEATURES]:
            fail("Workload optimization requires the %s feature" % feature[1:])
    return {
        _MODE: "opt",
        _PROFILE: attr.profile,
    }

optimize = transition(
    implementation = _optimize_impl,
    inputs = _CONFLICTS + [_FEATURES],
    outputs = [_MODE, _PROFILE],
)

# The toolchain's implicit profile dependency and the wrapper's output
# group must reach the same producer. Clear profile use before resolving
# any of its dependencies, including the program that will generate it.
collect = transition(
    implementation = lambda settings, attr: {_MODE: "opt", _PROFILE: None},
    inputs = [],
    outputs = [_MODE, _PROFILE],
)

instrument = transition(
    implementation = lambda settings, attr: {_GENERATE: "."},
    inputs = [],
    outputs = [_GENERATE],
)
