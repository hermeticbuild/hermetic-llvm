"""Explicit, ordered runtime options, independent of application --copt flags."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@rules_cc//cc/toolchains:args.bzl", "cc_args")
load("@rules_cc//cc/toolchains:args_list.bzl", "cc_args_list")
load("//toolchain/runtimes:configuration.bzl", "runtime_build_configuration", "runtime_compilation_mode")
load(":catalog.bzl", "runtime_features")

RuntimeProfileInfo = provider("Ordered options applied when building a target runtime.", fields = ["options"])

OPTION_NAMES = ["copts", "cxxopts", "conlyopts", "linkopts"]

_NATIVE_OPTIONS = ["fission", "force_pic", "collect_code_coverage", "per_file_copt", "fdo_instrument", "cs_fdo_instrument", "fdo_optimize", "cs_fdo_profile"]

def _option_value(value):
    if type(value) == "list":
        return [str(v) for v in value]
    return value if type(value) in ["NoneType", "string", "bool", "int"] else str(value)

def _capture_impl(settings, _attr):
    values = {
        name: _option_value(settings["//command_line_option:" + name])
        for name in _NATIVE_OPTIONS
    }

    # Bazel 8/9 expose the list of compilation modes; Bazel 10's option
    # converter exposes the canonical command-line spelling instead. Keep
    # archive compatibility and the split-debug guard identical on both APIs.
    fission = values["fission"]
    if type(fission) == "string":
        if fission == "no":
            values["fission"] = []
        elif fission == "yes":
            values["fission"] = ["fastbuild", "opt", "dbg"]
        else:
            values["fission"] = fission.split(",")

    # A label/path is not a fingerprint of an FDO file's contents. Some native
    # option values are opaque Java objects, whose string forms lose their
    # settings entirely. Neither is safe to use as an archive compatibility key.
    values["unfingerprinted"] = [
        name
        for name in _NATIVE_OPTIONS
        if (name in ["fdo_instrument", "cs_fdo_instrument", "fdo_optimize", "cs_fdo_profile"] and values[name] != None) or
           "<unknown object " in str(values[name])
    ]
    return {"//config:runtime_native_option_snapshot": json.encode(values)}

_capture = transition(
    implementation = _capture_impl,
    inputs = ["//command_line_option:" + name for name in _NATIVE_OPTIONS],
    outputs = ["//config:runtime_native_option_snapshot"],
)

native_options = rule(
    implementation = lambda ctx: [BuildSettingInfo(value = json.encode(dict(json.decode(ctx.attr._snapshot[0][BuildSettingInfo].value), strip = ctx.attr.strip_mode)))],
    attrs = {
        "strip_mode": attr.string(mandatory = True),
        "_snapshot": attr.label(default = "//config:runtime_native_option_snapshot", cfg = _capture),
        "_allowlist_function_transition": attr.label(default = "@bazel_tools//tools/allowlists/function_transition_allowlist"),
    },
)

def _profile_impl(ctx):
    return ctx.super() + [RuntimeProfileInfo(options = {key: getattr(ctx.attr, key) for key in OPTION_NAMES})]

_profile = rule(
    implementation = _profile_impl,
    parent = cc_args_list,
    attrs = {key: attr.string_list() for key in OPTION_NAMES},
) if bazel_features.rules.rule_extension_apis_available else None

def runtime_profile(name, copts = [], cxxopts = [], conlyopts = [], linkopts = [], **kwargs):
    """Apply exactly these runtime options and expose their matching metadata.

    Lists are ordered; no shell splitting or flag normalization is performed.
    Options may be configurable with select(). Application options remain reset.
    """
    if not _profile:
        if copts or cxxopts or conlyopts or linkopts:
            fail("Custom runtime profiles require Bazel's rule extension APIs (Bazel 8+)")
        cc_args_list(name = name, **kwargs)
        return
    options = {"copts": copts, "cxxopts": cxxopts, "conlyopts": conlyopts, "linkopts": linkopts}
    actions = {
        "copts": ["compile_actions"],
        "cxxopts": ["cpp_compile_actions", "objcpp_compile"],
        "conlyopts": ["c_compile_actions", "objc_compile"],
        "linkopts": ["link_actions"],
    }
    for key, values in options.items():
        cc_args(
            name = name + "." + key,
            args = values,
            actions = ["@rules_cc//cc/toolchains/actions:" + action for action in actions[key]],
            visibility = ["//visibility:private"],
        )
    _profile(
        name = name,
        args = [":" + name + "." + key for key in OPTION_NAMES],
        **dict(options, **kwargs)
    )

def build_profile(ctx):
    """Read the effective profile at publication and selection boundaries.

    Returns:
        The compatibility metadata of the selected runtime build profile.
    """
    profile = ctx.attr._runtime_profile[0]
    native = json.decode(ctx.attr._native_options[0][BuildSettingInfo].value)
    mode = runtime_compilation_mode(ctx.attr._runtime_optimization[BuildSettingInfo].value)

    # Fission modes that never run in this runtime configuration change neither
    # compiler flags nor debug payloads. Do not make them a compatibility key.
    if type(native.get("fission")) == "list":
        native["fission"] = [mode] if mode in native["fission"] else []
    if RuntimeProfileInfo not in profile:
        native["unfingerprinted"].append("runtime_profile")
    return {
        "options": profile[RuntimeProfileInfo].options if RuntimeProfileInfo in profile else {key: [] for key in OPTION_NAMES},
        "optimization": ctx.attr._runtime_optimization[BuildSettingInfo].value,
        "compilation_mode": mode,
        "features": runtime_features(ctx.features),
        "disabled_features": runtime_features(ctx.disabled_features),
        "macos_minimum_os": str(ctx.fragments.apple.macos_minimum_os_flag or "14.0"),
        "native_options": native,
        "settings": {
            "empty_sysroot": ctx.attr._empty_sysroot[BuildSettingInfo].value,
            "stub_libgcc_s": ctx.attr._stub_libgcc_s[BuildSettingInfo].value,
        },
    }

PROFILE_ATTRS = {
    "_runtime_profile": attr.label(default = "//config:runtime_profile", cfg = runtime_build_configuration),
    "_runtime_optimization": attr.label(default = "//config:runtimes_optimization_mode"),
    "_native_options": attr.label(default = "//runtimes/prebuilt:native_options", cfg = runtime_build_configuration),
    "_empty_sysroot": attr.label(default = "//config:empty_sysroot"),
    "_stub_libgcc_s": attr.label(default = "//config:experimental_stub_libgcc_s"),
    "_allowlist_function_transition": attr.label(default = "@bazel_tools//tools/allowlists/function_transition_allowlist"),
}
