"""Expose the configured output directory for stable generated-source paths."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")

runtime_bin_directory = rule(
    implementation = lambda ctx: [BuildSettingInfo(value = ctx.bin_dir.path)],
)
