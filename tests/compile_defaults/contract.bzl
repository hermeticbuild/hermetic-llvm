"""Checks the compile defaults that cc_toolchain lets a caller change."""

load("@bazel_tools//tools/cpp:toolchain_utils.bzl", "find_cpp_toolchain", "use_cpp_toolchain")
load("@rules_cc//cc:action_names.bzl", "ACTION_NAMES")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@with_cfg.bzl", "with_cfg")

# Flags of the default toolchain in opt mode that tests/compile_defaults
# changes, and the flags it changes them to.
_DEFAULT_CXX_FLAGS = ["-std=c++17", "-Wall", "-g0", "-D_FORTIFY_SOURCE=1", "-DNDEBUG"]
_CHANGED_CXX_FLAGS = ["-std=c++20", "-g3"]

# Flags that neither changes.
_UNCHANGED_FLAGS = ["-O2", "-fstack-protector", "-ffunction-sections"]

def _command_line(toolchain, features, action_name, source_file):
    return cc_common.get_memory_inefficient_command_line(
        feature_configuration = features,
        action_name = action_name,
        variables = cc_common.create_compile_variables(
            cc_toolchain = toolchain,
            feature_configuration = features,
            source_file = source_file,
            output_file = source_file + ".o",
        ),
    )

def _check(args, present, absent):
    for flag in present:
        if flag not in args:
            fail("%s is missing: %s" % (flag, args))
    for flag in absent:
        if flag in args:
            fail("%s is present: %s" % (flag, args))

def _contract_impl(ctx):
    toolchain = find_cpp_toolchain(ctx)
    features = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = toolchain,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features,
    )
    cxx_args = _command_line(toolchain, features, ACTION_NAMES.cpp_compile, "probe.cc")
    c_args = _command_line(toolchain, features, ACTION_NAMES.c_compile, "probe.c")

    c_defaults = [flag for flag in _DEFAULT_CXX_FLAGS if not flag.startswith("-std=")]
    c_changes = [flag for flag in _CHANGED_CXX_FLAGS if not flag.startswith("-std=")]
    if ctx.attr.changed_defaults:
        _check(cxx_args, _CHANGED_CXX_FLAGS + _UNCHANGED_FLAGS, _DEFAULT_CXX_FLAGS)
        _check(c_args, c_changes + _UNCHANGED_FLAGS, c_defaults + ["-std=c++20"])
    else:
        _check(cxx_args, _DEFAULT_CXX_FLAGS + _UNCHANGED_FLAGS, _CHANGED_CXX_FLAGS)
        _check(c_args, c_defaults + _UNCHANGED_FLAGS, c_changes + ["-std=c++17"])

    report = ctx.actions.declare_file(ctx.label.name + ".json")
    ctx.actions.write(report, json.encode_indent({
        "c_args": c_args,
        "changed_defaults": ctx.attr.changed_defaults,
        "cxx_args": cxx_args,
    }) + "\n")
    return [DefaultInfo(files = depset([report]))]

compile_defaults_contract = rule(
    implementation = _contract_impl,
    attrs = {
        "changed_defaults": attr.bool(mandatory = True),
    },
    fragments = ["cpp"],
    toolchains = use_cpp_toolchain(),
)

# Both build the contract in opt mode, where all the changed defaults apply.
with_changed_defaults, _with_changed_defaults_internal = with_cfg(native.filegroup).set(
    "compilation_mode",
    "opt",
).set(
    "platforms",
    [Label(":platform")],
).extend(
    "extra_toolchains",
    [str(Label(":toolchain"))],
).build()

with_default_toolchain, _with_default_toolchain_internal = with_cfg(native.filegroup).set(
    "compilation_mode",
    "opt",
).build()
