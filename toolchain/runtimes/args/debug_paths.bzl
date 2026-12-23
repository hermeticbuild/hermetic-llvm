"""Let Bazel map the generated-source prefix along with the input paths."""

load("@bazel_skylib//rules/directory:providers.bzl", "create_directory_info")

runtime_bin_directory = rule(
    implementation = lambda ctx: [create_directory_info(
        entries = {},
        human_readable = str(ctx.label),
        path = ctx.bin_dir.path,
        transitive_files = depset(),
    )],
)
