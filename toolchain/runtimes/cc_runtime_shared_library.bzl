load("@llvm//toolchain/runtimes:with_cfg_runtimes_common.bzl", "CXX_STDLIB_INHERITED_SANITIZERS", "configure_builder_for_runtimes")
load("@rules_cc//cc:cc_shared_library.bzl", "cc_shared_library")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load("@with_cfg.bzl", "with_cfg")

_builder = with_cfg(
    cc_shared_library,
    extra_providers = [CcSharedLibraryInfo],
)

cc_runtime_stage0_shared_library, _cc_stage0_shared_library_internal = configure_builder_for_runtimes(_builder.clone(), "stage0", "dynamic").build()

# Linux needs the stage-1 libc search directory for pthread. Select the stage
# here so wildcard builds cannot also build libc++abi with the wrong toolchain.
cc_runtime_libcxxabi_shared_library, _cc_libcxxabi_shared_library_internal = configure_builder_for_runtimes(
    _builder.clone(),
    select({
        "@platforms//os:linux": "stage1",
        "//conditions:default": "stage0",
    }),
    "dynamic",
    inherit_sanitizers = CXX_STDLIB_INHERITED_SANITIZERS,
).build()

cc_runtime_stage1_shared_library, _cc_stage1_shared_library_internal = configure_builder_for_runtimes(_builder.clone(), "stage1", "dynamic").build()

# Both shared C++ runtimes inherit the caller's allowlisted sanitizers.
# The consuming executable supplies the sanitizer runtime.
cc_runtime_stage1_cxxstdlib_shared_library, _cc_stage1_cxxstdlib_shared_library_internal = configure_builder_for_runtimes(
    _builder.clone(),
    "stage1",
    "dynamic",
    inherit_sanitizers = CXX_STDLIB_INHERITED_SANITIZERS,
).build()

cc_runtime_stage2_shared_library, _cc_stage2_shared_library_internal = configure_builder_for_runtimes(_builder.clone(), "stage2", "dynamic").build()
cc_runtime_stage3_shared_library, _cc_stage3_shared_library_internal = configure_builder_for_runtimes(_builder.clone(), "stage3", "dynamic").build()

# cc_shared_library does not declare a dSYM. Keep the dylib as the single
# default file for consumers and also build the bundle on top-level requests.
def _sanitizer_library_impl(ctx):
    lib = ctx.attr.library
    providers = [lib[DefaultInfo], lib[CcSharedLibraryInfo]]
    groups = lib[OutputGroupInfo]
    if not ctx.file.dsymutil:
        return providers + [groups]

    dylib = ctx.file.library
    dsym = ctx.actions.declare_directory(dylib.basename + ".dSYM")
    inputs = [dylib]
    for dep in ctx.attr.deps:
        for linker_input in dep[CcInfo].linking_context.linker_inputs.to_list():
            for library in linker_input.libraries:
                # A debug map references individual objects or archive members
                # depending on --start_end_lib.
                inputs.extend(library.pic_objects or library.objects or [])
                archive = library.pic_static_library or library.static_library
                if archive:
                    inputs.append(archive)

    # dsymutil also records its input path in the bundle's relocation YAML.
    # Run from the bin directory so both the debug map and YAML use the
    # same configuration-independent paths.
    prefix = ctx.bin_dir.path + "/"
    ctx.actions.run_shell(
        mnemonic = "RuntimeDsym",
        command = 'tool="$PWD/$1"; cd "$2" && exec "$tool" -o "$3" "$4"',
        arguments = [
            ctx.file.dsymutil.path,
            ctx.bin_dir.path,
            dsym.path.removeprefix(prefix),
            dylib.path.removeprefix(prefix),
        ],
        tools = [ctx.file.dsymutil],
        inputs = depset(inputs),
        outputs = [dsym],
    )
    bundles = depset([dsym])
    return providers + [OutputGroupInfo(
        main_shared_library_output = groups.main_shared_library_output,
        interface_library = groups.interface_library,
        dsyms = bundles,
        _hidden_top_level_INTERNAL_ = bundles,
    )]

_sanitizer_library = rule(
    implementation = _sanitizer_library_impl,
    attrs = {
        "library": attr.label(allow_single_file = True, providers = [CcSharedLibraryInfo]),
        "deps": attr.label_list(providers = [CcInfo]),
        "dsymutil": attr.label(allow_single_file = True, cfg = "exec"),
    },
)

# with_cfg requires both generated rules to be bound at module scope.
# buildifier: disable=unused-variable
_sanitizer, _sanitizer_internal = configure_builder_for_runtimes(
    with_cfg(_sanitizer_library, extra_providers = [CcSharedLibraryInfo]),
    "stage0",
    "dynamic",
).build()

def cc_runtime_sanitizer_shared_library(name, deps, visibility, **kwargs):
    """Link a sanitizer runtime and collect Darwin debug information."""
    cc_shared_library(
        name = name + "_link",
        deps = deps,
        tags = ["manual"],
        visibility = ["//visibility:private"],
        **kwargs
    )
    _sanitizer(
        name = name,
        library = ":" + name + "_link",
        deps = select({
            "@platforms//os:macos": deps,
            "//conditions:default": [],
        }),
        dsymutil = select({
            "@platforms//os:macos": Label("//tools:dsymutil"),
            "//conditions:default": None,
        }),
        visibility = visibility,
    )
