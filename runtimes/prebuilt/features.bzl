"""Configuration-level feature predicate shared by all runtime components."""

load(":catalog.bzl", "features_match", "profiles_match")
load(":profile.bzl", "PROFILE_ATTRS", "build_profile")

def _runtime_feature_match_impl(ctx):
    active = [name for flag, name in ctx.attr.flags.items() if flag[config_common.FeatureFlagInfo].value == "true"]
    matches = features_match(json.decode(ctx.attr.capabilities), active) and profiles_match(json.decode(ctx.attr.build_profile), build_profile(ctx))
    return [config_common.FeatureFlagInfo(value = "true" if matches else "false")]

runtime_feature_match = rule(
    implementation = _runtime_feature_match_impl,
    attrs = {
        "capabilities": attr.string(mandatory = True),
        "flags": attr.label_keyed_string_dict(mandatory = True),
        "build_profile": attr.string(mandatory = True),
    } | PROFILE_ATTRS,
    fragments = ["apple"],
)
