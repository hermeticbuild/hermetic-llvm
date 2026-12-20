"""Detect dependencies that would silently train a different profile."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@rules_cc//cc/private/rules_impl/fdo:fdo_profile.bzl", "FdoProfileInfo")  # buildifier: disable=bzl-visibility

visibility("private")

_ProfilesInfo = provider(
    doc = "Profiles selected by this target and its native dependencies.",
    fields = {"inputs": "Indexed profiles used in this subgraph."},
)
_EDGES = ["deps", "implementation_deps", "dynamic_deps", "link_extra_lib", "malloc"]

def _profiles_impl(_target, ctx):
    direct = []
    for profile in [ctx.attr._base, ctx.attr._cs]:
        if profile and FdoProfileInfo in profile:
            direct.append(profile[FdoProfileInfo].artifact)
    transitive = []
    for edge in _EDGES:
        deps = getattr(ctx.rule.attr, edge, [])
        for dep in deps if type(deps) == "list" else [deps]:
            if type(dep) == "Target" and _ProfilesInfo in dep:
                transitive.append(dep[_ProfilesInfo].inputs)
    return [_ProfilesInfo(inputs = depset(direct, transitive = transitive))]

profile_identity = aspect(
    implementation = _profiles_impl,
    attr_aspects = _EDGES,
    attrs = {
        "_base": attr.label(default = configuration_field(fragment = "cpp", name = "fdo_profile")),
        "_cs": attr.label(default = configuration_field(fragment = "cpp", name = "cs_fdo_profile") if bazel_features.cc.supports_starlarkified_toolchains else ":unused"),
    },
)

def check_profile_identity(target, base, cs):
    """Reject extra configured instances of the selected profiles."""
    for profile in target[_ProfilesInfo].inputs.to_list():
        if profile != base and profile != cs:
            fail("A dependency of %s selects a different FDO profile (%s). Use a fixed .profdata input across configuration transitions." % (target.label, profile.path))
