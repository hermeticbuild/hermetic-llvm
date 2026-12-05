"""Builds each runtime once for the target and the exec consumers of a platform and MSVC CRT."""

load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load("//config:defs.bzl", "INSTRUMENTATION_SETTINGS")

_CONSUMER = "//toolchain/runtimes:consumer"
_CONSUMER_PLATFORMS = "//toolchain/runtimes:consumer_platforms"

_FEATURES = "//command_line_option:features"

_HOST_PLATFORM = "//command_line_option:host_platform"
_IS_EXEC = "//command_line_option:is exec configuration"
_MACOS_MINIMUM_OS = "//command_line_option:macos_minimum_os"
_PLATFORMS = "//command_line_option:platforms"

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

def _record_consumer_impl(settings, _attr):
    host_platform = settings[_HOST_PLATFORM]
    result = {_CONSUMER: json.encode({
        "macos_minimum_os": str(settings[_MACOS_MINIMUM_OS]) if settings[_MACOS_MINIMUM_OS] != None else None,
        "msvc_crt": [feature for feature in settings[_FEATURES] if feature in _MSVC_CRT_FEATURES],
        "platforms": [_platform(platform, host_platform) for platform in settings[_PLATFORMS]],
    })}

    selected = _HOST_SANITIZER_SETTINGS if settings[_IS_EXEC] else _SANITIZER_SETTINGS
    for setting, host_setting, selected_setting in zip(_SANITIZER_SETTINGS, _HOST_SANITIZER_SETTINGS, selected):
        result[setting] = False
        result[host_setting] = settings[selected_setting]
    return result

_record_consumer = transition(
    implementation = _record_consumer_impl,
    inputs = [
        _FEATURES,
        _HOST_PLATFORM,
        _IS_EXEC,
        _MACOS_MINIMUM_OS,
        _PLATFORMS,
    ] + _SANITIZER_SETTINGS + _HOST_SANITIZER_SETTINGS,
    outputs = [_CONSUMER] + _SANITIZER_SETTINGS + _HOST_SANITIZER_SETTINGS,
)

def _restore_consumer_impl(settings, _attr):
    features = settings[_FEATURES]
    if settings[_CONSUMER]:
        consumer = json.decode(settings[_CONSUMER])
        macos_minimum_os = consumer["macos_minimum_os"]
        platforms = consumer["platforms"]
        features = [feature for feature in features if feature not in _MSVC_CRT_FEATURES] + consumer["msvc_crt"]
    else:
        macos_minimum_os = settings[_MACOS_MINIMUM_OS]
        platforms = settings[_PLATFORMS]

    return {
        _CONSUMER: "",
        _CONSUMER_PLATFORMS: ",".join([str(platform) for platform in platforms]),
        _FEATURES: features,
        _MACOS_MINIMUM_OS: macos_minimum_os,
        _PLATFORMS: platforms,
    }

_restore_consumer = transition(
    implementation = _restore_consumer_impl,
    inputs = [_CONSUMER, _FEATURES, _MACOS_MINIMUM_OS, _PLATFORMS],
    outputs = [_CONSUMER, _CONSUMER_PLATFORMS, _FEATURES, _MACOS_MINIMUM_OS, _PLATFORMS],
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
        visibility = visibility,
        tags = tags,
        testonly = testonly,
    )
