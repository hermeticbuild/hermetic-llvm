"""Check musl's loader-critical link policy and its declared inputs."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")

def _shared_link_policy_test_impl(ctx):
    env = analysistest.begin(ctx)
    links = [action for action in analysistest.target_actions(env) if action.mnemonic == "CppLink"]
    asserts.equals(env, 1, len(links))
    if links:
        action = links[0]
        flags = action.argv
        for flag in ["-Wl,--no-undefined", "-Wl,--exclude-libs=libbuiltins.a"]:
            asserts.true(env, flag in flags, "Missing musl shared-link policy: " + flag)
        asserts.false(env, "-Wl,--exclude-libs=ALL" in flags)
        dynamic_lists = [flag.removeprefix("-Wl,--dynamic-list=") for flag in flags if flag.startswith("-Wl,--dynamic-list=")]
        asserts.equals(env, 1, len(dynamic_lists))
        inputs = action.inputs.to_list()
        for path in dynamic_lists:
            asserts.true(env, path in [file.path for file in inputs], "dynamic.list must be a declared linker input")
        asserts.true(env, any([
            "/_objs/builtins/" in file.path or ("builtins" in file.basename and file.basename.endswith(".a"))
            for file in inputs
        ]), "musl libc.so must link compiler builtins itself")
    return analysistest.end(env)

shared_link_policy_test = analysistest.make(
    _shared_link_policy_test_impl,
    config_settings = {
        "//command_line_option:start_end_lib": False,
        "//command_line_option:platforms": str(Label("//platforms:linux_aarch64_musl")),
        str(Label("//toolchain:runtime_stage")): "stage0",
        str(Label("//runtimes:linkmode")): "dynamic",
        str(Label("//config:msan")): False,
        str(Label("//config:host_msan")): False,
    },
)
