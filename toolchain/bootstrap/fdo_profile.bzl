"""Rules for generating an LLVM bootstrap FDO profile."""

load("@rules_cc//cc:action_names.bzl", "ACTION_NAMES")
load("@rules_cc//cc:find_cc_toolchain.bzl", "CC_TOOLCHAIN_TYPE", "find_cc_toolchain", "use_cc_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/private/rules_impl/fdo:fdo_profile.bzl", "FdoProfileInfo")  # buildifier: disable=bzl-visibility

LLVMFDOProfileRawInfo = provider(
    doc = "Raw LLVM profiles produced for one target platform.",
    fields = {
        "profraws": "Depset of raw LLVM profile files.",
    },
)

def _profile_merge_transition_impl(_settings, _attr):
    return {
        "//command_line_option:fdo_profile": None,
        "//toolchain:bootstrap_stage": "stage1_from_source",
    }

_profile_merge_transition = transition(
    implementation = _profile_merge_transition_impl,
    inputs = [],
    outputs = [
        "//command_line_option:fdo_profile",
        "//toolchain:bootstrap_stage",
    ],
)

def _llvm_fdo_profile_data_impl(ctx):
    cc_toolchain = find_cc_toolchain(ctx)
    feature_configuration = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc_toolchain,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features,
    )
    llvm_profdata = cc_common.get_tool_for_action(
        feature_configuration = feature_configuration,
        action_name = ACTION_NAMES.llvm_profdata,
    )
    profdata = ctx.actions.declare_file(ctx.label.name + ".profdata")
    profraws = depset(transitive = [
        profile[LLVMFDOProfileRawInfo].profraws
        for profile in ctx.attr.profiles
    ])

    merge_args = ctx.actions.args()
    merge_args.add("merge")
    merge_args.add("--output")
    merge_args.add(profdata)
    merge_args.add_all(profraws)

    ctx.actions.run(
        executable = llvm_profdata,
        arguments = [merge_args],
        inputs = profraws,
        tools = cc_toolchain.all_files,
        outputs = [profdata],
        mnemonic = "LLVMFDOProfileMerge",
        progress_message = "Merging LLVM FDO profiles for %{label}",
        execution_requirements = {"supports-path-mapping": "1"},
        toolchain = CC_TOOLCHAIN_TYPE,
    )

    return [
        DefaultInfo(files = depset([profdata])),
        FdoProfileInfo(
            artifact = profdata,
            proto_profile_artifact = None,
            memprof_artifact = None,
        ),
    ]

llvm_fdo_profile_data = rule(
    implementation = _llvm_fdo_profile_data_impl,
    attrs = {
        "profiles": attr.label_list(
            mandatory = True,
            providers = [LLVMFDOProfileRawInfo],
            doc = "Target-platform training workloads merged into this profile.",
        ),
    },
    cfg = _profile_merge_transition,
    fragments = ["cpp"],
    toolchains = use_cc_toolchain(),
)
