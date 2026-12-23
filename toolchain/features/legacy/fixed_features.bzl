"""Share trailing flag templates across runtime stages and link modes."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@rules_cc//cc/toolchains:feature_set.bzl", "cc_feature_set")
load("@with_cfg.bzl", "with_cfg")

# Use the ordinary program defaults. CPU-specific templates and aspect tools
# still see the caller's platform and compiler options.
_shared_flags = (
    with_cfg(cc_feature_set)
        .set(Label("//toolchain:runtime_stage"), "complete")
        .set(Label("//runtimes:linkmode"), "dynamic")
        .build()[0]
) if bazel_features.rules.rule_extension_apis_available else None

def legacy_feature_set(name, prefix, shared_flags):
    """Combines the ordered flag templates for one compiler.

    Args:
      name: Feature set label.
      prefix: Features to configure in the caller's configuration.
      shared_flags: Trailing features independent of runtime stage and linkage.
    """
    if _shared_flags:
        group = name + "_shared_flags"
        _shared_flags(name = group, all_of = shared_flags)
        shared_flags = [":" + group]

    cc_feature_set(name = name, all_of = prefix + shared_flags)
