"""Checks a toolchain declared outside @llvm with declare_cc_toolchains."""

load("@bazel_tools//tools/cpp:toolchain_utils.bzl", "find_cpp_toolchain", "use_cpp_toolchain")
load("@rules_cc//cc:action_names.bzl", "ACTION_NAMES")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@with_cfg.bzl", "with_cfg")

EXTRA_COMPILE_FLAG = "-DDECLARED_TOOLCHAIN_EXTRA_ARG"

def _contract_impl(ctx):
    toolchain = find_cpp_toolchain(ctx)
    features = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = toolchain,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features,
    )
    compile_args = cc_common.get_memory_inefficient_command_line(
        feature_configuration = features,
        action_name = ACTION_NAMES.cpp_compile,
        variables = cc_common.create_compile_variables(
            cc_toolchain = toolchain,
            feature_configuration = features,
            source_file = "probe.cc",
            output_file = "probe.o",
        ),
    )
    if EXTRA_COMPILE_FLAG not in compile_args:
        fail("%s is missing: %s" % (EXTRA_COMPILE_FLAG, compile_args))

    report = ctx.actions.declare_file(ctx.label.name + ".json")
    ctx.actions.write(report, json.encode_indent({"compile_args": compile_args}) + "\n")
    return [DefaultInfo(files = depset([report]))]

declared_toolchain_contract = rule(
    implementation = _contract_impl,
    fragments = ["cpp"],
    toolchains = use_cpp_toolchain(),
)

with_declared_toolchain, _with_declared_toolchain_internal = with_cfg(native.filegroup).set(
    "platforms",
    [Label(":platform")],
).extend(
    "extra_toolchains",
    [str(Label(":toolchain"))],
).build()
