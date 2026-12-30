load("@llvm//toolchain/runtimes:with_cfg_runtimes_common.bzl", "CXX_STDLIB_INHERITED_SANITIZERS", "configure_builder_for_runtimes")
load("@rules_cc//cc:cc_shared_library.bzl", "cc_shared_library")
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

# The builder for libgcc_s.so.1 (llvm-libgcc), which links the compiler-rt
# builtins into a shared library and exports them. The builtins are normally
# compiled with hidden visibility, and hidden symbols cannot be exported
# whatever the version script says, so this builder recompiles them with
# default visibility for that one library.
_libgcc_builder = configure_builder_for_runtimes(_builder.clone(), "stage1", "dynamic")
_libgcc_builder.set(Label("//config:compiler_rt_builtins_hide_symbols"), False)
cc_runtime_stage1_libgcc_shared_library, _cc_stage1_libgcc_shared_library_internal = _libgcc_builder.build()
