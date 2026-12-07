"""Import target runtimes without depending on the runtimes being imported."""

load("@rules_cc//cc:find_cc_toolchain.bzl", "find_cc_toolchain", "use_cc_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")

_stage0 = transition(
    implementation = lambda _settings, _attr: {"//toolchain:runtime_stage": "stage0"},
    inputs = [],
    outputs = ["//toolchain:runtime_stage"],
)

def _runtime_import_impl(ctx):
    toolchain = find_cc_toolchain(ctx)
    configuration = cc_common.configure_features(ctx = ctx, cc_toolchain = toolchain)
    library = ctx.file.library
    debug_symbols = ctx.files.debug_symbols
    notices = ctx.files.notice_files
    shared = ctx.attr.kind == "shared"
    link = cc_common.create_library_to_link(
        actions = ctx.actions,
        cc_toolchain = toolchain,
        feature_configuration = configuration,
        dynamic_library = library if shared else None,
        static_library = None if shared else library,
    )
    linker_input = cc_common.create_linker_input(owner = ctx.label, libraries = depset([link]), additional_inputs = depset(debug_symbols + notices))
    providers = [
        DefaultInfo(files = depset([library]), runfiles = ctx.runfiles(files = ([library] if shared else []) + debug_symbols + notices)),
        OutputGroupInfo(runtime_debug_symbols = depset(debug_symbols), runtime_notices = depset(notices)),
        CcInfo(linking_context = cc_common.create_linking_context(linker_inputs = depset([linker_input]))),
    ]
    if shared:
        providers.append(CcSharedLibraryInfo(
            dynamic_deps = depset(),
            exports = [str(ctx.label)],
            link_once_static_libs = [],
            linker_input = linker_input,
        ))
    return providers

runtime_import = rule(
    implementation = _runtime_import_impl,
    cfg = _stage0,
    attrs = {
        "library": attr.label(mandatory = True, allow_single_file = True),
        "kind": attr.string(mandatory = True, values = ["static", "shared"]),
        "debug_symbols": attr.label_list(allow_files = True),
        "notice_files": attr.label_list(allow_files = True),
        "_allowlist_function_transition": attr.label(default = "@bazel_tools//tools/allowlists/function_transition_allowlist"),
    },
    fragments = ["cpp"],
    toolchains = use_cc_toolchain(),
)
