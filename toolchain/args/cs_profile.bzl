"""Supply CS counts to the in-process LTO backend used by CFI."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@rules_cc//cc/private/rules_impl/fdo:fdo_profile.bzl", "FdoProfileInfo")  # buildifier: disable=bzl-visibility

visibility("private")

def _cs_profile_impl(ctx):
    # rules_cc supplies the merged profile to compile and distributed
    # backend actions, but omits both the variable and input from links.
    base = ctx.attr._base
    cs = ctx.attr._cs
    if ctx.var["COMPILATION_MODE"] != "opt" or not base or not cs or FdoProfileInfo not in base or FdoProfileInfo not in cs:
        return [config_common.FeatureFlagInfo(value = "false")]

    inputs = [base[FdoProfileInfo].artifact, cs[FdoProfileInfo].artifact]

    # Native Bazel also accepts archives. Only rules_cc unpacks those.
    if not all([file and file.extension in ("profdata", "profraw") for file in inputs]):
        return [config_common.FeatureFlagInfo(value = "false")]
    output = ctx.actions.declare_file("link/MergedCS.profdata")
    args = ctx.actions.args()
    args.add("merge")
    args.add("-j", 1)
    args.add("-o", output)
    args.add_all(inputs)
    ctx.actions.run(
        executable = ctx.executable._profdata,
        arguments = [args],
        inputs = inputs,
        outputs = [output],
        mnemonic = "FdoLinkProfile",
        toolchain = None,
    )
    return [
        config_common.FeatureFlagInfo(value = "true"),
        DefaultInfo(files = depset([output])),
    ]

cs_profile = rule(
    implementation = _cs_profile_impl,
    attrs = {
        "_base": attr.label(default = configuration_field(fragment = "cpp", name = "fdo_profile")),
        "_cs": attr.label(default = configuration_field(fragment = "cpp", name = "cs_fdo_profile") if bazel_features.cc.supports_starlarkified_toolchains else None),
        "_profdata": attr.label(default = "//tools:llvm-profdata", cfg = "exec", executable = True, allow_files = True),
    },
)
