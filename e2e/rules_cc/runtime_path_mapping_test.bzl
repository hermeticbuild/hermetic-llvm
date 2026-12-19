"""Checks that only the staged runtime toolchains opt compiles and their module map into path mapping."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")
load("@bazel_tools//tools/cpp:toolchain_utils.bzl", "find_cpp_toolchain", "use_cpp_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")

_RUNTIME_STAGE = "@llvm//toolchain:runtime_stage"

_MAPPED_ACTIONS = [
    "c-compile",
    "c++-compile",
    "assemble",
    "preprocess-assemble",
    "objc-compile",
    "objc++-compile",
    "clif-match",
]

_UNMAPPED_ACTIONS = [
    "c++-header-parsing",
    "c++-link-static-library",
    "c++-link-executable",
    "c++-link-dynamic-library",
    "lto-backend",
    "c++-module-compile",
    "c++-module-codegen",
    "linkstamp-compile",
]

_ToolchainRequirementsInfo = provider(
    doc = "Execution requirements of the cc toolchain, by action name.",
    fields = ["stage", "requirements"],
)

def _stage_transition_impl(_settings, attr):
    return {_RUNTIME_STAGE: attr.stage}

_stage_transition = transition(
    implementation = _stage_transition_impl,
    inputs = [],
    outputs = [_RUNTIME_STAGE],
)

def _toolchain_requirements_impl(ctx):
    cc_toolchain = find_cpp_toolchain(ctx)
    feature_configuration = cc_common.configure_features(
        ctx = ctx,
        cc_toolchain = cc_toolchain,
        requested_features = ctx.features,
        unsupported_features = ctx.disabled_features,
    )
    return [_ToolchainRequirementsInfo(
        stage = ctx.attr.stage,
        requirements = {
            action: cc_common.get_execution_requirements(
                feature_configuration = feature_configuration,
                action_name = action,
            )
            for action in _MAPPED_ACTIONS + _UNMAPPED_ACTIONS
            if cc_common.action_is_enabled(
                feature_configuration = feature_configuration,
                action_name = action,
            )
        },
    )]

def _staged_musl_transition_impl(_settings, attr):
    return {
        _RUNTIME_STAGE: attr.stage,
        "//command_line_option:platforms": ["@llvm//platforms:linux_x86_64_musl"],
    }

# The staged module maps for musl name generated headers, those for glibc don't.
_staged_musl_transition = transition(
    implementation = _staged_musl_transition_impl,
    inputs = [],
    outputs = [_RUNTIME_STAGE, "//command_line_option:platforms"],
)

_CompileInputsInfo = provider(
    doc = "The inputs of the C++ compiles of a target.",
    fields = ["files"],
)

def _compile_inputs_impl(target, _ctx):
    return [_CompileInputsInfo(files = depset(transitive = [
        action.inputs
        for action in target.actions
        if action.mnemonic == "CppCompile"
    ]))]

_compile_inputs = aspect(implementation = _compile_inputs_impl)

def _staged_module_map_check_impl(ctx):
    inputs = ctx.attr.library[0][_CompileInputsInfo].files.to_list()
    module_maps = [file for file in inputs if file.extension == "modulemap"]
    if len(module_maps) != 1:
        fail("%s: expected one toolchain module map, got: %s" % (ctx.label, module_maps))

    # Path mapped like the staged compiles, so the module map and the headers
    # it names have to be below the same output directory.
    checked = ctx.actions.declare_file(ctx.label.name + ".checked")
    args = ctx.actions.args()
    args.add(module_maps[0])
    args.add(checked)
    ctx.actions.run_shell(
        inputs = module_maps,
        outputs = [checked],
        arguments = [args],
        command = """
set -euo pipefail
output_root="${1%%/*}"
bin_dir="${1%%/external/*}"
headers=0
while IFS='"' read -r declaration header _; do
  [[ "$declaration" == *"textual header "* && "$header" == "$output_root"/* ]] || continue
  if [[ "$header" != "$bin_dir"/* ]]; then
    echo "$1 names $header, which is not in $bin_dir" >&2
    exit 1
  fi
  headers=$((headers + 1))
done < "$1"
if (( headers == 0 )); then
  echo "$1 names no generated headers" >&2
  exit 1
fi
echo "$headers" > "$2"
""",
        execution_requirements = {"supports-path-mapping": ""},
        mnemonic = "CheckStagedModuleMap",
    )
    return [DefaultInfo(files = depset([checked]))]

staged_module_map_check = rule(
    doc = "Fails to build if the toolchain module map of a staged compile names generated headers by a path other than the one the compile uses.",
    implementation = _staged_module_map_check_impl,
    attrs = {
        "library": attr.label(
            mandatory = True,
            aspects = [_compile_inputs],
            cfg = _staged_musl_transition,
        ),
        "stage": attr.string(mandatory = True),
    },
)

toolchain_requirements = rule(
    implementation = _toolchain_requirements_impl,
    attrs = {"stage": attr.string(mandatory = True)},
    cfg = _stage_transition,
    fragments = ["cpp"],
    toolchains = use_cpp_toolchain(),
)

def _runtime_path_mapping_test_impl(ctx):
    env = analysistest.begin(ctx)
    for target in ctx.attr.stages:
        info = target[_ToolchainRequirementsInfo]
        staged = info.stage != "complete"
        for action in _MAPPED_ACTIONS:
            requirements = info.requirements.get(action, [])
            if ("supports-path-mapping" in requirements) != staged:
                fail("%s: with runtime_stage=%s, %s should %sbe path mapped, got: %s" % (
                    ctx.label,
                    info.stage,
                    action,
                    "" if staged else "not ",
                    requirements,
                ))
        for action in _UNMAPPED_ACTIONS:
            requirements = info.requirements.get(action, [])
            if "supports-path-mapping" in requirements:
                fail("%s: with runtime_stage=%s, %s should not be path mapped, got: %s" % (
                    ctx.label,
                    info.stage,
                    action,
                    requirements,
                ))
    return analysistest.end(env)

runtime_path_mapping_test = rule(
    implementation = _runtime_path_mapping_test_impl,
    analysis_test = True,
    attrs = {"stages": attr.label_list(providers = [_ToolchainRequirementsInfo])},
    test = True,
)
