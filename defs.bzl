def exec_test(rule, *, name, tags = [], args = [], env = {}, data = [], inner_data = [], tools = [], **kwargs):
    """Builds and runs a test on the execution platform.

    Use this for tests of build tools or tests that inspect target artifacts.
    For example, llvm-readelf can inspect an ARM64 binary on an x86_64 worker.
    If the test launches the target binary directly, use a regular sh_test or
    cc_test. Bazel 9 selects a runner compatible with the target platform by
    default. With Bazel 8, put a compatible execution platform first.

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
            also applies to the outer test.
    """
    rule(
        name = name + "_",
        data = inner_data,
        tags = tags + (["manual"] if "manual" not in tags else []),
        **kwargs
    )

    _exec_test(
        name = name,
        inner = name + "_",
        tags = tags,
        args = args,
        env = env,
        data = data,
        tools = tools,
        target_compatible_with = kwargs.get("target_compatible_with", []),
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
            cfg = "exec",
            mandatory = True,
        ),
        "data": attr.label_list(
            doc = "Target artifacts available to the test.",
            allow_files = True,
        ),
        "tools": attr.label_list(
            doc = "Tools built for the execution platform.",
            cfg = "exec",
            allow_files = True,
        ),
        "env": attr.string_dict(
            doc = "Test environment with locations expanded against data and tools.",
        ),
    },
    # The executable is built in the rule's exec configuration. Override
    # Bazel's implicit target-matching test toolchain so the test runner uses
    # the same unconstrained execution-platform selection as this rule.
    exec_groups = {
        "test": exec_group(),
    },
    test = True,
)
