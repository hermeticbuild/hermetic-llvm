load("@bazel_features//:features.bzl", "bazel_features")
load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo", "bool_flag", "bool_setting", "string_flag")

OPTIMIZATION_MODES = [
    "debug",
    "optimized",
]

FASTBUILD_OPTIMIZATION_MODES = [
    "O0",
    "O1",
    "O2",
    "O3",
    "Og",
    "Os",
    "Oz",
]

INSTRUMENTATION_SETTINGS = [
    "ubsan",
    "cfi",
    "msan",
    "dfsan",
    "nsan",
    "safestack",
    "rtsan",
    "tysan",
    "tsan",
    "asan",
    "lsan",
    "xray",
    "fuzzer",
]

# Older Bazel versions expose the execution bit only as a transition input.
_exec_configuration = transition(
    implementation = lambda settings, attr: {
        "//config:exec_configuration": settings["//command_line_option:is exec configuration"],
    },
    inputs = ["//command_line_option:is exec configuration"],
    outputs = ["//config:exec_configuration"],
)

_EXEC_ATTRS = {} if bazel_features.rules.is_tool_configuration_public else {
    "_exec_configuration": attr.label(
        default = "//config:exec_configuration",
        cfg = _exec_configuration,
    ),
}

def _is_exec_configuration(ctx):
    if bazel_features.rules.is_tool_configuration_public:
        return ctx.configuration.is_tool_configuration()
    return ctx.attr._exec_configuration[0][BuildSettingInfo].value

def _target_bool_flag_impl(ctx):
    value = str(ctx.attr.setting[BuildSettingInfo].value).lower()
    if _is_exec_configuration(ctx):
        value = "false"
    return [config_common.FeatureFlagInfo(value = value)]

_target_bool_flag = rule(
    implementation = _target_bool_flag_impl,
    attrs = _EXEC_ATTRS | {
        "setting": attr.label(mandatory = True),
    },
)

def _host_bool_flag_impl(ctx):
    value = str(ctx.attr.setting[BuildSettingInfo].value).lower()
    if not _is_exec_configuration(ctx):
        value = "false"
    return [config_common.FeatureFlagInfo(value = value)]

_host_bool_flag = rule(
    implementation = _host_bool_flag_impl,
    attrs = _EXEC_ATTRS | {
        "setting": attr.label(mandatory = True),
    },
)

def _selected_sanitizer_bool_flag_impl(ctx):
    setting = ctx.attr.host_setting if _is_exec_configuration(ctx) else ctx.attr.target_setting
    return [config_common.FeatureFlagInfo(value = str(setting[BuildSettingInfo].value).lower())]

_selected_sanitizer_bool_flag = rule(
    implementation = _selected_sanitizer_bool_flag_impl,
    attrs = _EXEC_ATTRS | {
        "host_setting": attr.label(mandatory = True),
        "target_setting": attr.label(mandatory = True),
    },
)

def _selected_string_flag_impl(ctx):
    setting = ctx.attr.host_setting if _is_exec_configuration(ctx) else ctx.attr.target_setting
    return [config_common.FeatureFlagInfo(value = setting[BuildSettingInfo].value)]

_selected_string_flag = rule(
    implementation = _selected_string_flag_impl,
    attrs = _EXEC_ATTRS | {
        "host_setting": attr.label(mandatory = True),
        "target_setting": attr.label(mandatory = True),
    },
)

def _bazel_fdo_instrument_requested_transition_impl(settings, _attr):
    requested = settings["//command_line_option:fdo_instrument"] or settings["//command_line_option:cs_fdo_instrument"]
    return {"//config:bazel_fdo_instrument_requested": bool(requested)}

_bazel_fdo_instrument_requested_transition = transition(
    implementation = _bazel_fdo_instrument_requested_transition_impl,
    inputs = ["//command_line_option:fdo_instrument", "//command_line_option:cs_fdo_instrument"],
    outputs = ["//config:bazel_fdo_instrument_requested"],
)

def _bazel_fdo_instrument_requested_config_impl(ctx):
    requested = ctx.attr._requested[0][BuildSettingInfo].value
    return [config_common.FeatureFlagInfo(value = "true" if requested else "false")]

_bazel_fdo_instrument_requested_config = rule(
    doc = "\"true\" when --fdo_instrument or --cs_fdo_instrument is set, else \"false\".",
    implementation = _bazel_fdo_instrument_requested_config_impl,
    attrs = {
        "_requested": attr.label(
            default = "//config:bazel_fdo_instrument_requested",
            cfg = _bazel_fdo_instrument_requested_transition,
        ),
    },
)

def _declare_sanitizer_config_setting(sanitizer):
    target_setting_name = "target_" + sanitizer
    target_feature_name = sanitizer + "_target_config"
    target_config_setting = target_setting_name + "_enabled"
    _target_bool_flag(
        name = target_feature_name,
        # not target_setting_name
        setting = sanitizer,
    )
    native.config_setting(
        name = target_config_setting,
        flag_values = {
            target_feature_name: "true",
        },
    )

    host_setting_name = "host_" + sanitizer
    host_feature_name = sanitizer + "_host_config"
    host_config_setting = host_setting_name + "_enabled"
    _host_bool_flag(
        name = host_feature_name,
        setting = host_setting_name,
    )
    native.config_setting(
        name = host_config_setting,
        flag_values = {
            host_feature_name: "true",
        },
    )

    # Keep the separate host and target predicates for direct users; common
    # selectors need one result for this configuration.
    selected_feature_name = sanitizer + "_selected_config"
    _selected_sanitizer_bool_flag(
        name = selected_feature_name,
        host_setting = host_setting_name,
        target_setting = sanitizer,
    )
    native.config_setting(
        name = sanitizer + "_enabled",
        flag_values = {selected_feature_name: "true"},
    )

def config_settings():
    if not bazel_features.rules.is_tool_configuration_public:
        bool_setting(name = "exec_configuration", build_setting_default = False)

    for prefix in ["", "host_"]:
        string_flag(
            name = prefix + "musl_linkage",
            build_setting_default = "static",
            values = ["static", "dynamic"],
        )
        string_flag(
            name = prefix + "musl_dynamic_linker",
            build_setting_default = "",
        )
    for setting in ["musl_linkage", "musl_dynamic_linker"]:
        _selected_string_flag(
            name = setting + "_selected_config",
            target_setting = ":" + setting,
            host_setting = ":host_" + setting,
        )
    native.config_setting(
        name = "musl_dynamic_linkage",
        flag_values = {":musl_linkage_selected_config": "dynamic"},
    )
    native.config_setting(
        name = "musl_static_linkage",
        constraint_values = ["//constraints/libc:musl"],
        flag_values = {":musl_linkage_selected_config": "static"},
    )
    native.config_setting(
        name = "musl_default_interpreter",
        flag_values = {":musl_dynamic_linker_selected_config": ""},
    )
    native.config_setting(
        name = "musl_msan_enabled",
        constraint_values = ["//constraints/libc:musl"],
        flag_values = {":msan_selected_config": "true"},
    )
    string_flag(
        name = "darwin_linker",
        build_setting_default = "lld",
        values = ["lld", "apple"],
    )
    native.config_setting(
        name = "darwin_apple_linker",
        flag_values = {":darwin_linker": "apple"},
    )

    native.config_setting(
        name = "darwin_lld_linker",
        flag_values = {":darwin_linker": "lld"},
    )

    # Compiler semantics: suppress implicit C++ headers and implicit C++
    # libraries independently. Explicit consumer dependencies remain valid.
    # Target policy must not leak into unrelated execution tools.
    # Supported on Bazel 9+ only.
    # Bazel 8: --experimental_exclude_starlark_flags_from_exec_config resets
    # all Starlark flags; allowlist other required exec flags with
    # --experimental_propagate_custom_flag, excluding these two settings.
    bool_flag(
        name = "nostdincxx",
        build_setting_default = False,
        scope = "target",
    )
    native.config_setting(
        name = "nostdincxx_enabled",
        flag_values = {"nostdincxx": "true"},
    )

    # Supported on Bazel 9+ only.
    bool_flag(
        name = "nostdlibxx",
        build_setting_default = False,
        scope = "target",
    )
    native.config_setting(
        name = "nostdlibxx_enabled",
        flag_values = {"nostdlibxx": "true"},
    )

    # This flag controls the optimization mode for the compilation of the target
    # prequisites like the standard C library, the C++ standard library,
    # the unwinder, etc.
    #
    # Setting this to "debug" will compile these libraries with debug symbols
    # and frame pointers where applicable. Sanitizers use -O1 in debug mode,
    # matching compiler-rt; the other runtimes use -O0.
    string_flag(
        name = "runtimes_optimization_mode",
        values = OPTIMIZATION_MODES,
        build_setting_default = "optimized",
    )

    for optimization_mode in OPTIMIZATION_MODES:
        native.config_setting(
            name = "runtimes_optimization_mode_{}".format(optimization_mode),
            flag_values = {
                ":runtimes_optimization_mode": optimization_mode,
            },
        )

    # This flag controls the optimization level used when compiling in fastbuild
    # mode (-c fastbuild).
    string_flag(
        name = "fastbuild_optimization_mode",
        values = FASTBUILD_OPTIMIZATION_MODES,
        build_setting_default = "O0",
        scope = "target",
    )

    for optimization_mode in FASTBUILD_OPTIMIZATION_MODES:
        native.config_setting(
            name = "fastbuild_optimization_mode_{}".format(optimization_mode),
            flag_values = {
                ":fastbuild_optimization_mode": optimization_mode,
            },
        )

    # This flag controls whether we compile and link with --sysroot=/dev/null
    # to ensure hermeticity.
    #
    # This is useful if dependencies that you do not control link against host system
    # libraries and you want to allow this behavior. (Hello rust_std).
    bool_flag(
        name = "empty_sysroot",
        build_setting_default = True,
    )

    # This flag makes a dummy gcc_s library to link against.
    #
    # libgcc_s is a shared library (only libgcc_s.so exists) that is required
    # when creating or linking against a shared library that uses c++ exceptions
    # that may cross the library boundary.
    #
    # This toolchain currently doesn't support linking dynamically against an
    # unwinder, which means that this toolchain doesn't support cross boundary
    # c++ exceptions for the moment (and the only unwinder supported is libunwind).
    # Yet, it is possible for dependencies that you do not control to pass -lgcc_s
    # linker flags.
    #
    # Since rustc passes this flag, we default to enabling this flag to make this toolchain
    # more broadly compatible out-of-the-box. If you know what you are doing and do not want
    # to no-op these flags, you can disable this behavior.
    #
    # In theory, we should implement llvm-libgcc and provide these libs into the resource directory.
    bool_flag(
        name = "experimental_stub_libgcc_s",
        build_setting_default = True,
    )

    for setting in INSTRUMENTATION_SETTINGS:
        bool_flag(
            name = setting,
            build_setting_default = False,
        )
        bool_flag(
            name = "host_{}".format(setting),
            build_setting_default = False,
        )
        _declare_sanitizer_config_setting(setting)

    # Only --fdo_instrument enables ordinary profile generation.
    string_flag(
        name = "fdo_instrumentation",
        build_setting_default = "ir",
        scope = "target",
        values = ["frontend", "ir", "ir_temporal"],
    )
    native.config_setting(
        name = "fdo_instrumentation_frontend",
        flag_values = {":fdo_instrumentation": "frontend"},
        visibility = ["//toolchain/args:__pkg__"],
    )
    native.config_setting(
        name = "fdo_instrumentation_ir_temporal",
        flag_values = {":fdo_instrumentation": "ir_temporal"},
        visibility = ["//toolchain/features:__pkg__"],
    )

    # This config setting matches when --fdo_instrument or --cs_fdo_instrument
    # is set, so the profile runtime can be staged for the link.
    #
    # Both flags take an arbitrary path, which no config_setting can match.
    # Instead, a transition on :bazel_fdo_instrument_requested_config copies "either
    # flag is set" into :bazel_fdo_instrument_requested, and
    # :bazel_fdo_instrument_requested_config reports it back as a feature flag.
    bool_setting(
        name = "bazel_fdo_instrument_requested",
        build_setting_default = False,
        visibility = ["//visibility:private"],
    )
    _bazel_fdo_instrument_requested_config(
        name = "bazel_fdo_instrument_requested_config",
        visibility = ["//visibility:private"],
    )
    native.config_setting(
        name = "bazel_fdo_instrument_enabled",
        flag_values = {
            ":bazel_fdo_instrument_requested_config": "true",
        },
    )
