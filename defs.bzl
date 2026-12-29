load("@bazel_features//:features.bzl", "bazel_features")

_HAS_DEFAULT_TEST_TOOLCHAIN = bazel_features.toolchains.has_default_test_toolchain_type

def exec_test(rule, *, name, tags = [], args = [], env = {}, data = [], inner_data = [], tools = [], **kwargs):
    """Builds and runs a test on the execution platform.

    Use this for tests of build tools or tests that inspect target artifacts.
    For example, llvm-readelf can inspect an ARM64 binary on an x86_64 worker.
    For a binary built for the requested target, use a regular sh_test or
    cc_test. Bazel 9 matches the runner to the target by default. With Bazel 8,
    put a compatible execution platform first. If a transition fixes the
    binary's platform independently of the target, use exec_test with matching
    exec_compatible_with constraints.

    Args:
        rule: Rule that produces the test executable, such as sh_test.
        name: Name of the test target.
        tags: Tags applied to both the test and its inner executable.
        args: Arguments passed to the test.
        env: Environment variables for the test, with location expansion.
        data: Runfiles built in the target configuration.
        inner_data: Runfiles needed by the inner rule in the exec configuration,
            for example for location expansion in go_test.x_defs.
        tools: Runfiles built in the exec configuration, such as llvm-readelf.
        **kwargs: Attributes forwarded to the inner rule. target_compatible_with
            also applies to the outer test. exec_compatible_with constrains
            the runner, the inner executable and its tools.
    """
    rule(
        name = name + "_",
        data = inner_data,
        tags = tags + (["manual"] if "manual" not in tags else []),
        **kwargs
    )

    # Bazel 8's implicit test group inherits the rule's constraints. Bazel 9
    # lets us constrain the test group independently of the target platform.
    constraints = kwargs.get("exec_compatible_with", [])
    if _HAS_DEFAULT_TEST_TOOLCHAIN:
        runner_kwargs = {"exec_group_compatible_with": {"test": constraints}}
    else:
        runner_kwargs = {"exec_compatible_with": constraints}
    _exec_test(
        name = name,
        inner = name + "_",
        tags = tags,
        args = args,
        env = env,
        data = data,
        tools = tools,
        target_compatible_with = kwargs.get("target_compatible_with", []),
        **runner_kwargs
    )

def _exec_test_impl(ctx):
    inner = ctx.attr.inner[DefaultInfo]
    inner_executable = inner.files_to_run.executable
    out = ctx.actions.declare_file(ctx.label.name + ".exe") if inner_executable.extension == "exe" else ctx.outputs.executable

    ctx.actions.symlink(
        target_file = inner_executable,
        output = out,
    )

    data = ctx.attr.data + ctx.attr.tools
    runfiles = ctx.runfiles(ctx.files.data + ctx.files.tools).merge_all([
        target[DefaultInfo].default_runfiles
        for target in data
    ])

    return [
        DefaultInfo(
            files = depset([out]),
            executable = out,
            runfiles = runfiles.merge(inner.default_runfiles),
        ),
        RunEnvironmentInfo(
            environment = {
                k: ctx.expand_location(v, data)
                for k, v in ctx.attr.env.items()
            },
        ),
    ]

_exec_test = rule(
    implementation = _exec_test_impl,
    attrs = {
        "inner": attr.label(
            executable = True,
            cfg = config.exec("test"),
            mandatory = True,
        ),
        "data": attr.label_list(
            doc = "Target artifacts available to the test.",
            allow_files = True,
        ),
        "tools": attr.label_list(
            doc = "Tools built for the execution platform.",
            cfg = config.exec("test"),
            allow_files = True,
        ),
        "env": attr.string_dict(
            doc = "Test environment with locations expanded against data and tools.",
        ),
    },
    # The runner must match the inner executable and tools. Target artifacts
    # in data can use an unrelated platform.
    exec_groups = {"test": exec_group()} if _HAS_DEFAULT_TEST_TOOLCHAIN else {},
    test = True,
)
