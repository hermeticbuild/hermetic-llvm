"""Keep toolchain runtime builds independent of the application's profile."""

visibility("//toolchain/cc_runtimes")

# Disabling the features alone still lets the C++ toolchain resolve the
# profile label, which can depend on the very program using these runtimes.
FDO_OPTIONS = [
    "fdo_instrument",
    "fdo_profile",
    "fdo_optimize",
    "cs_fdo_instrument",
    "cs_fdo_profile",
    "cs_fdo_absolute_path",
    "xbinary_fdo",
]

FDO_RESETS = {"//command_line_option:" + option: None for option in FDO_OPTIONS} | {
    "//config:fdo_instrumentation": "ir",
}

reset_fdo = transition(
    implementation = lambda settings, attr: FDO_RESETS,
    inputs = [],
    outputs = FDO_RESETS.keys(),
)
