"""Builds each runtime once for the target and the exec consumers of a platform.

A runtime goes through `cfg = "exec"`, so a target and an exec consumer of the
same platform reach it in one configuration. The exec transition resets the
options the runtime still has to share with its consumer, so they are recorded
in one flag before it and restored after it.
"""

load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load("//config:defs.bzl", "INSTRUMENTATION_SETTINGS")

_CONSUMER = "//toolchain/runtimes:consumer"
_CONSUMER_PLATFORMS = "//toolchain/runtimes:consumer_platforms"

# --experimental_propagate_custom_flag matches the canonical label.
_CONSUMER_LABEL = str(Label(_CONSUMER))

_COMPILATION_MODE = "//command_line_option:compilation_mode"
_FEATURES = "//command_line_option:features"
_HOST_PLATFORM = "//command_line_option:host_platform"
_IS_EXEC = "//command_line_option:is exec configuration"
_MACOS_MINIMUM_OS = "//command_line_option:macos_minimum_os"
_PLATFORMS = "//command_line_option:platforms"
_XCODE_VERSION = "//command_line_option:xcode_version"
_XCODE_VERSION_CONFIG = "//command_line_option:xcode_version_config"

_HOST_PLATFORM_ALIAS = str(Label("@bazel_tools//tools:host_platform"))

_MSVC_CRT_FEATURES = [
    "dynamic_link_msvcrt",
    "-dynamic_link_msvcrt",
    "static_link_msvcrt",
    "-static_link_msvcrt",
]

_SANITIZER_SETTINGS = ["//config:" + sanitizer for sanitizer in INSTRUMENTATION_SETTINGS]
_HOST_SANITIZER_SETTINGS = ["//config:host_" + sanitizer for sanitizer in INSTRUMENTATION_SETTINGS]

def _platform(platform, host_platform):
    if str(platform) != _HOST_PLATFORM_ALIAS:
        return str(platform)
    if str(host_platform) != _HOST_PLATFORM_ALIAS:
        return str(host_platform)
    return str(Label("@platforms//host"))

def _record_consumer_impl(settings, attr):
    host_platform = settings[_HOST_PLATFORM]

    # An exec consumer builds with the host_ sanitizers.
    selected = _HOST_SANITIZER_SETTINGS if settings[_IS_EXEC] else _SANITIZER_SETTINGS

    # The exec transition swaps --compilation_mode and --features for their
    # host_ values, so both are recorded: MSVC picks the debug CRT from the
    # compilation mode and the static CRT from the features, and the runtimes
    # must link with the consumer. The sanitizers are recorded too, so that
    # only this flag has to survive the exec transition. The macOS minimum and
    # the MSVC CRT are dropped for consumers that do not read them, so
    # that those consumers share one runtime.
    result = {_CONSUMER: json.encode({
        "compilation_mode": str(settings[_COMPILATION_MODE]),
        "features": [
            feature
            for feature in settings[_FEATURES]
            if attr.consumer_target == "msvc" or feature not in _MSVC_CRT_FEATURES
        ],
        "macos_minimum_os": str(settings[_MACOS_MINIMUM_OS]) if attr.consumer_target == "macos" and settings[_MACOS_MINIMUM_OS] != None else None,
        "platforms": [_platform(platform, host_platform) for platform in settings[_PLATFORMS]],
        "sanitizers": [
            sanitizer
            for sanitizer, setting in zip(INSTRUMENTATION_SETTINGS, selected)
            if settings[setting]
        ],
    })}
    for setting in _SANITIZER_SETTINGS + _HOST_SANITIZER_SETTINGS:
        result[setting] = False

    # The runtimes never read Xcode, so they all keep the Bazel defaults. The
    # reset is here because with_cfg would make the config a dependency.
    result[_XCODE_VERSION] = None
    result[_XCODE_VERSION_CONFIG] = str(Label("@bazel_tools//tools/cpp:host_xcodes"))
    return result

_record_consumer = transition(
    implementation = _record_consumer_impl,
    inputs = [
        _COMPILATION_MODE,
        _FEATURES,
        _HOST_PLATFORM,
        _IS_EXEC,
        _MACOS_MINIMUM_OS,
        _PLATFORMS,
    ] + _SANITIZER_SETTINGS + _HOST_SANITIZER_SETTINGS,
    outputs = [_CONSUMER, _XCODE_VERSION, _XCODE_VERSION_CONFIG] + _SANITIZER_SETTINGS + _HOST_SANITIZER_SETTINGS,
)

_MISSING_CONSUMER = """\
{} did not survive the exec transition, so the runtimes cannot be built for \
their consumer. With --experimental_exclude_starlark_flags_from_exec_config on \
Bazel 8, add --experimental_propagate_custom_flag={}."""

def _restore_consumer_impl(settings, _attr):
    if not settings[_CONSUMER]:
        # Bazel applies a rule transition a second time to check whether it is
        # idempotent. That second pass sees the restored configuration, where
        # the consumer is cleared but the consumer platforms are set.
        if settings[_IS_EXEC] and not settings[_CONSUMER_PLATFORMS]:
            fail(_MISSING_CONSUMER.format(_CONSUMER_LABEL, _CONSUMER_LABEL))

        # Already restored, or built directly as a top-level target.
        return {
            _CONSUMER: "",
            _CONSUMER_PLATFORMS: settings[_CONSUMER_PLATFORMS] or ",".join([str(platform) for platform in settings[_PLATFORMS]]),
            _COMPILATION_MODE: settings[_COMPILATION_MODE],
            _FEATURES: settings[_FEATURES],
            _MACOS_MINIMUM_OS: settings[_MACOS_MINIMUM_OS],
            _PLATFORMS: settings[_PLATFORMS],
        } | {setting: settings[setting] for setting in _SANITIZER_SETTINGS + _HOST_SANITIZER_SETTINGS}

    consumer = json.decode(settings[_CONSUMER])
    result = {
        _CONSUMER: "",
        _CONSUMER_PLATFORMS: ",".join(consumer["platforms"]),
        _COMPILATION_MODE: consumer["compilation_mode"],
        _FEATURES: consumer["features"],
        _MACOS_MINIMUM_OS: consumer["macos_minimum_os"],
        _PLATFORMS: consumer["platforms"],
    }

    # The runtime is in the exec configuration, where the host_ sanitizers apply.
    for sanitizer, setting, host_setting in zip(INSTRUMENTATION_SETTINGS, _SANITIZER_SETTINGS, _HOST_SANITIZER_SETTINGS):
        result[setting] = False
        result[host_setting] = sanitizer in consumer["sanitizers"]
    return result

_restore_consumer = transition(
    implementation = _restore_consumer_impl,
    inputs = [
        _CONSUMER,
        _CONSUMER_PLATFORMS,
        _COMPILATION_MODE,
        _FEATURES,
        _IS_EXEC,
        _MACOS_MINIMUM_OS,
        _PLATFORMS,
    ] + _SANITIZER_SETTINGS + _HOST_SANITIZER_SETTINGS,
    outputs = [
        _CONSUMER,
        _CONSUMER_PLATFORMS,
        _COMPILATION_MODE,
        _FEATURES,
        _MACOS_MINIMUM_OS,
        _PLATFORMS,
    ] + _SANITIZER_SETTINGS + _HOST_SANITIZER_SETTINGS,
)

_FORWARDED_PROVIDERS = [CcInfo, CcSharedLibraryInfo, OutputGroupInfo]

def _forward_impl(ctx):
    target = ctx.attr.actual
    return [target[provider] for provider in _FORWARDED_PROVIDERS if provider in target] + [
        DefaultInfo(
            files = target[DefaultInfo].files,
            data_runfiles = target[DefaultInfo].data_runfiles,
            default_runfiles = target[DefaultInfo].default_runfiles,
        ),
    ]

_runtime_exec = rule(
    doc = "Forwards a runtime built in the exec configuration of the consumer.",
    implementation = _forward_impl,
    cfg = _record_consumer,
    attrs = {
        "actual": attr.label(cfg = "exec", mandatory = True),
        "consumer_target": attr.string(doc = "`macos` for a consumer that reads the macOS minimum, `msvc` for one that reads the MSVC CRT, else empty."),
    },
)

_runtime_restore = rule(
    doc = "Forwards a runtime built for the consumer platform.",
    implementation = _forward_impl,
    cfg = _restore_consumer,
    attrs = {
        "actual": attr.label(mandatory = True),
    },
)

def runtime_target(rule):
    """Returns a macro that builds `rule` in the exec configuration of its consumer, for the consumer platform."""
    return lambda name, visibility = None, tags = None, testonly = None, **kwargs: _runtime_target(
        rule = rule,
        name = name,
        visibility = visibility,
        tags = tags,
        testonly = testonly,
        kwargs = kwargs,
    )

def _runtime_target(*, rule, name, visibility, tags, testonly, kwargs):
    rule(
        name = name + ".runtime",
        visibility = ["//visibility:private"],
        tags = tags,
        testonly = testonly,
        **kwargs
    )
    _runtime_restore(
        name = name + ".restore",
        actual = ":" + name + ".runtime",
        visibility = ["//visibility:private"],
        tags = tags,
        testonly = testonly,
    )
    _runtime_exec(
        name = name,
        actual = ":" + name + ".restore",
        # Resolved in the consumer configuration, which _record_consumer reads.
        # The labels are resolved here, not in the module of the caller.
        consumer_target = select({
            Label("@platforms//os:macos"): "macos",
            Label("//constraints/windows/abi:msvc"): "msvc",
            "//conditions:default": "",
        }),
        visibility = visibility,
        tags = tags,
        testonly = testonly,
    )
