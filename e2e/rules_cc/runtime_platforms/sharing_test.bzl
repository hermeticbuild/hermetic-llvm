"""Check which configured runtime artifacts reach a consumer on each platform."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")

_Consumer = provider(fields = ["archive", "color"])

def _consumer_impl(ctx):
    return [
        DefaultInfo(files = depset([ctx.file.runtime])),
        _Consumer(archive = ctx.file.runtime, color = ctx.attr.color),
    ]

consumer = rule(
    implementation = _consumer_impl,
    attrs = {
        "color": attr.string(),
        "runtime": attr.label(mandatory = True, allow_single_file = True),
    },
)

_PLATFORMS = "//command_line_option:platforms"
_TOOLS = "//command_line_option:extra_toolchains"
_MODE = "//command_line_option:compilation_mode"
_COPT = "//command_line_option:copt"

def _options(platform, mode = "opt", tools = [], copt = []):
    return {_PLATFORMS: [Label(platform)], _MODE: mode, _TOOLS: tools, _COPT: copt}

def _split_impl(_settings, _attr):
    runtime = "@llvm//platforms:linux_x86_64"
    tools = [str(Label("@llvm_toolchains//:all"))]
    return {
        "base": _options(runtime),
        "red": _options(":red", copt = ["-DCALLER_ONLY"]),
        "blue": _options(":blue"),
        "green": _options(":green"),
        "base_dbg": _options(runtime, mode = "dbg"),
        "red_dbg": _options(":red", mode = "dbg"),
        "base_override": _options(runtime, tools = tools),
        "red_override": _options(":red", tools = tools),
    }

_split = transition(
    implementation = _split_impl,
    inputs = [],
    outputs = [_PLATFORMS, _TOOLS, _MODE, _COPT],
)

def _sharing_test_impl(ctx):
    env = unittest.begin(ctx)
    archives = {}
    for case, target in ctx.split_attr.consumer.items():
        archives[case] = target[_Consumer].archive
        if case in ["red", "blue", "green"]:
            asserts.equals(env, case, target[_Consumer].color, "consumer select() on " + case)

    for color in ["red", "blue"]:
        asserts.equals(env, archives["base"], archives[color], color + " must use the base runtime")
    asserts.true(env, archives["base"] != archives["green"], "unmapped platform must keep its own runtime")

    asserts.equals(env, archives["base_dbg"], archives["red_dbg"])
    asserts.true(env, archives["red_dbg"] != archives["red"], "runtime must keep the caller's compilation mode")
    asserts.true(env, archives["red_override"] != archives["base_override"], "extra toolchains must retain the original platform")
    return unittest.end(env)

sharing_test = unittest.make(
    _sharing_test_impl,
    attrs = {
        "consumer": attr.label(cfg = _split),
        "_allowlist_function_transition": attr.label(default = "@bazel_tools//tools/allowlists/function_transition_allowlist"),
    },
)
