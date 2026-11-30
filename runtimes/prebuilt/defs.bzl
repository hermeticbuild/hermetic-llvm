"""Keep the runtime facade stable while choosing a prebuilt or source build."""

load("@runtime_prebuilts//:catalog.bzl", "RUNTIME_ARTIFACTS")
load(":catalog.bzl", "RUNTIME_FEATURES", "split_debug_requested")
load(":profile.bzl", "PROFILE_ATTRS", "build_profile")

def _missing_impl(ctx):
    active = [name for flag, name in zip(ctx.attr._selected_features, RUNTIME_FEATURES) if flag[config_common.FeatureFlagInfo].value == "true"]
    profile = build_profile(ctx)
    reason = "\nSPLIT-DWARF RUNTIME DELIVERY IS NOT IMPLEMENTED; a prebuilt must not silently omit DWO/DWP files." if split_debug_requested(profile) else ""
    fail("NO COMPATIBLE PREBUILT RUNTIME for {}.{}\nRequested sanitizer features: {}\nRequested build profile: {}\nEnable --@llvm//config:runtime_allow_source_fallback or disable --@llvm//config:runtime_allow_download to compile it from source.".format(ctx.attr.artifact, reason, active, json.encode(profile)))

_missing = rule(
    implementation = _missing_impl,
    attrs = {
        "artifact": attr.string(mandatory = True),
        "_selected_features": attr.label_list(default = [Label("//config:" + feature + "_selected_config") for feature in RUNTIME_FEATURES]),
    } | PROFILE_ATTRS,
    fragments = ["apple"],
)

def runtime_alias(name, actual, artifact = None, **kwargs):
    """Forward the same providers from an exact prebuilt or the source target."""
    artifact = artifact or native.package_name().removeprefix("runtimes/") + "/" + name
    source = name + ".from_source"
    fallback = name + ".fallback"
    missing = name + ".missing"
    native.alias(name = source, actual = actual, visibility = ["//visibility:private"], tags = ["manual"])
    _missing(name = missing, artifact = artifact, visibility = ["//visibility:private"], tags = ["manual"])
    native.alias(
        name = fallback,
        actual = select({
            str(Label("//config:runtime_downloads_disabled")): ":" + source,
            str(Label("//config:runtime_allow_source_fallback_enabled")): ":" + source,
            "//conditions:default": ":" + missing,
        }),
        visibility = ["//visibility:private"],
        tags = ["manual"],
    )
    native.alias(
        name = name,
        actual = select(RUNTIME_ARTIFACTS.get(artifact, {}) | {"//conditions:default": ":" + fallback}),
        **kwargs
    )

def runtime_aliases(targets, **kwargs):
    """Expose a set of source targets through the stable runtime facade."""
    for name, actual in targets.items():
        runtime_alias(name = name, actual = actual, **kwargs)
