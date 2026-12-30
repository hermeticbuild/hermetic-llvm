load("@llvm//toolchain/runtimes:runtime_configuration.bzl", "runtime_target")
load("@llvm//toolchain/runtimes:with_cfg_runtimes_common.bzl", "CXX_STDLIB_INHERITED_SANITIZERS", "configure_builder_for_runtimes")
load("@rules_cc//cc:cc_shared_library.bzl", "cc_shared_library")
load("@rules_cc//cc/common:cc_shared_library_info.bzl", "CcSharedLibraryInfo")
load("@with_cfg.bzl", "with_cfg")

_builder = with_cfg(
    cc_shared_library,
    extra_providers = [CcSharedLibraryInfo],
)

# buildifier: disable=unused-variable
_cc_runtime_stage0_shared_library, _cc_stage0_shared_library_internal = configure_builder_for_runtimes(_builder.clone(), "stage0", "dynamic").build()

# Linux needs the stage-1 libc search directory for pthread. Select the stage
# here so wildcard builds cannot also build libc++abi with the wrong toolchain.
# buildifier: disable=unused-variable
_cc_runtime_libcxxabi_shared_library, _cc_libcxxabi_shared_library_internal = configure_builder_for_runtimes(
    _builder.clone(),
    select({
        "@platforms//os:linux": "stage1",
        "//conditions:default": "stage0",
    }),
    "dynamic",
    inherit_sanitizers = CXX_STDLIB_INHERITED_SANITIZERS,
).build()

# buildifier: disable=unused-variable
_cc_runtime_stage1_shared_library, _cc_stage1_shared_library_internal = configure_builder_for_runtimes(_builder.clone(), "stage1", "dynamic").build()

# Both shared C++ runtimes inherit the caller's allowlisted sanitizers.
# The consuming executable supplies the sanitizer runtime.
# buildifier: disable=unused-variable
_cc_runtime_stage1_cxxstdlib_shared_library, _cc_stage1_cxxstdlib_shared_library_internal = configure_builder_for_runtimes(
    _builder.clone(),
    "stage1",
    "dynamic",
    inherit_sanitizers = CXX_STDLIB_INHERITED_SANITIZERS,
).build()

# buildifier: disable=unused-variable
_cc_runtime_stage2_shared_library, _cc_stage2_shared_library_internal = configure_builder_for_runtimes(_builder.clone(), "stage2", "dynamic").build()

# buildifier: disable=unused-variable
_cc_runtime_stage3_shared_library, _cc_stage3_shared_library_internal = configure_builder_for_runtimes(_builder.clone(), "stage3", "dynamic").build()

cc_runtime_stage0_shared_library = runtime_target(_cc_runtime_stage0_shared_library)
cc_runtime_libcxxabi_shared_library = runtime_target(_cc_runtime_libcxxabi_shared_library)
cc_runtime_stage1_shared_library = runtime_target(_cc_runtime_stage1_shared_library)
cc_runtime_stage1_cxxstdlib_shared_library = runtime_target(_cc_runtime_stage1_cxxstdlib_shared_library)
cc_runtime_stage2_shared_library = runtime_target(_cc_runtime_stage2_shared_library)
cc_runtime_stage3_shared_library = runtime_target(_cc_runtime_stage3_shared_library)
