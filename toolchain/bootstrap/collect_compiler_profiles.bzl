"""Collect profiles from the compiler used to build a Bazel binary."""

load(":fdo_profile.bzl", "LLVMFDOProfileRawInfo")
load(":transition_settings.bzl", "LLVM_TOOLS", "SANITIZER_FLAGS", "TRAINING_CPUS", "disable_sanitizers")

def _profile_generation_transition_impl(settings, attr):
    platforms = settings["//command_line_option:extra_execution_platforms"]

    # Bazel schedules ThinLTO backends on the default exec group. That group
    # must run the same compiler as the compile and link toolchain.
    worker = attr.execution_platform
    transition_settings = {
        "//command_line_option:extra_execution_platforms": [worker] + [platform for platform in platforms if platform != worker],
        "//command_line_option:fdo_profile": None,
        "//command_line_option:platforms": str(attr.target_platform),
        "//toolchain:runtime_stage": "complete",
        # Exec tools and runtimes stay on Stage 1. The target-scoped CPU
        # selects Stage 2 only for the workload.
        "//toolchain:bootstrap_stage": "stage1_from_source",
        "//toolchain/bootstrap:training_cpu": attr.compiler_cpu,
        "@llvm-project//llvm:driver-tools": LLVM_TOOLS,
    }

    disable_sanitizers(transition_settings)

    return transition_settings

_profile_generation_transition = transition(
    implementation = _profile_generation_transition_impl,
    inputs = ["//command_line_option:extra_execution_platforms"],
    outputs = [
        "//command_line_option:extra_execution_platforms",
        "//command_line_option:fdo_profile",
        "//command_line_option:platforms",
        "//toolchain:runtime_stage",
        "//toolchain:bootstrap_stage",
        "//toolchain/bootstrap:training_cpu",
        "@llvm-project//llvm:driver-tools",
    ] + SANITIZER_FLAGS,
)

_BuildActionsInfo = provider(
    doc = "Candidate actions for a compiler training workload.",
    fields = {"actions": "C/C++ build actions, including dependencies."},
)

_DEPENDENCIES = ["deps", "implementation_deps"]

def _collect_actions_impl(target, ctx):
    return [_BuildActionsInfo(actions = depset(
        direct = [
            action
            for action in target.actions
            if action.mnemonic in [
                "CppCompile",
                "CppArchive",
                "CppLTOIndexing",
                "CcLtoBackendCompile",
                "CppLink",
                "SolibSymlink",
            ]
        ],
        transitive = [
            dep[_BuildActionsInfo].actions
            for name in _DEPENDENCIES
            for dep in getattr(ctx.rule.attr, name, [])
            if _BuildActionsInfo in dep
        ],
    ))]

_collect_actions = aspect(
    implementation = _collect_actions_impl,
    attr_aspects = _DEPENDENCIES,
)

def _collect_compiler_profiles_impl(ctx):
    binary = ctx.attr.binary
    actions = binary[_BuildActionsInfo].actions.to_list()

    # cc_library registers alternatives such as PIC and non-PIC objects.
    # Walk back from the actual executable so requesting its profiles does
    # not cause otherwise unused actions to run.
    producers = {file: action for action in actions for file in action.outputs.to_list()}
    executable = binary[DefaultInfo].files_to_run.executable
    if executable not in producers:
        fail("Expected a C/C++ binary built from source, got {}".format(binary.label))

    pending = [producers[executable]]
    seen = {pending[0]: True}
    profiles = []
    for _ in range(len(actions)):
        if not pending:
            break

        action = pending.pop()
        if action.mnemonic not in ["CppArchive", "SolibSymlink"]:
            raw = [file for file in action.outputs.to_list() if file.extension == "profraw"]
            if len(raw) != 1:
                fail("Expected a compiler profile from {} for {}".format(action.mnemonic, binary.label))
            profiles.append(raw[0])

        if action.mnemonic == "CppCompile":
            continue

        for file in action.inputs.to_list():
            producer = producers.get(file)
            if producer and producer not in seen:
                pending.append(producer)
                seen[producer] = True

    profraws = depset(profiles)
    return [
        DefaultInfo(files = profraws),
        LLVMFDOProfileRawInfo(profraws = profraws),
    ]

collect_compiler_profiles = rule(
    implementation = _collect_compiler_profiles_impl,
    attrs = {
        "binary": attr.label(
            mandatory = True,
            aspects = [_collect_actions],
        ),
        "compiler_cpu": attr.string(
            mandatory = True,
            values = TRAINING_CPUS,
        ),
        "execution_platform": attr.string(
            mandatory = True,
            doc = "The compiler's execution platform as spelled in --extra_execution_platforms.",
        ),
        "target_platform": attr.label(mandatory = True),
    },
    cfg = _profile_generation_transition,
)
