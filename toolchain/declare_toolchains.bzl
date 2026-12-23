load("@bazel_features//:features.bzl", "bazel_features")
load("@rules_cc//cc/toolchains:legacy_tool.bzl", "cc_legacy_tool")
load("//platforms:common.bzl", "MSVC_TARGET_STAGE0_SUPPORTED_EXECS", "SUPPORTED_EXECS", "SUPPORTED_TARGETS")
load("//toolchain:merged_resource_directory.bzl", "merged_resource_directory")
load("//toolchain:selects.bzl", "platform_cc_tool_map", "platform_module_map", "platform_resource_dir", "platform_resource_include_dir")
load("//toolchain/args:resource_directory_args.bzl", "resource_directory_args")
load(":cc_toolchain.bzl", "cc_toolchain")

def _cc_toolchain_name(exec_os, exec_cpu):
    return exec_os + "_" + exec_cpu + "_cc_toolchain"

def _legacy_tools(name, exec_os):
    # Native Bazel 8 needs the legacy dwp path even with action configs. Once
    # any action-capable tool has a legacy path, it also requires the complete
    # legacy tool set. These declarations live at the compiler archive root:
    # native tool paths must be normalized and cannot cross repository roots.
    tools = {
        "ar": "llvm-ar",
        "cpp": "clang",
        "dwp": "llvm-dwp",
        "gcc": "clang",
        "ld": "ld.lld",
        "nm": "llvm-nm",
        "objdump": "llvm-objdump",
        "strip": "llvm-strip",
    }
    targets = []
    for tool, binary in tools.items():
        target = name + "_legacy_" + tool
        cc_legacy_tool(name = target, tool_name = tool, path = "bin/" + binary + (".exe" if exec_os == "windows" else ""))
        targets.append(":" + target)
    return targets

def _declare_cc_toolchains(*, execs, native_tool_paths = False):
    for (exec_os, exec_cpu) in execs:
        cc_toolchain_name = _cc_toolchain_name(exec_os, exec_cpu)
        legacy_tools = _legacy_tools(cc_toolchain_name, exec_os) if native_tool_paths else []
        msvc_case_overlays = [] if exec_os == "windows" else ["@llvm//toolchain/args/windows/msvc:case_overlays"]

        # Bind the directory beside the tool map, before another rule's exec
        # transition can select a different compiler installation.
        merged_resource_directory(
            name = cc_toolchain_name + "_resource_directory",
            parent = platform_resource_dir(exec_os, exec_cpu),
            srcs = ["@llvm//runtimes:resource_directory"],
        )
        resource_directory_args(
            name = cc_toolchain_name + "_resource_directory_args",
            compile_directory = platform_resource_dir(exec_os, exec_cpu),
            compile_include_directory = platform_resource_include_dir(exec_os, exec_cpu),
            link_directory = cc_toolchain_name + "_resource_directory",
        )

        # Even though `tool_map` has an exec transition, Bazel doesn't properly handle
        # binding a single `cc_toolchain` to multiple toolchains with different `exec_compatible_with`.
        # See https://github.com/bazelbuild/rules_cc/issues/299#issuecomment-2660340534
        cc_toolchain(
            name = cc_toolchain_name,
            tool_map = platform_cc_tool_map(exec_os, exec_cpu),
            legacy_tools = legacy_tools,
            visibility = ["//visibility:public"] if native_tool_paths else None,
            module_map = platform_module_map(exec_os, exec_cpu),
            # llvm-ar's default response-file parser follows the execution OS.
            supports_gnu_param_file_quoting = exec_os in ["linux", "macos"],
            # Windows process creation limits command lines to 32,767
            # characters, whichever OS the action targets.
            requires_compiler_param_files = exec_os == "windows",
            # Paths below describe the concrete execution filesystem. Keep
            # target semantics in //toolchain's ordered argument composition.
            extra_args = select({
                # UEFI has no runtimes to merge into a link directory, but its
                # compiles still need the shared builtin headers: the driver's
                # default directory beside the compiler is not an input.
                "@platforms//os:uefi": [cc_toolchain_name + "_resource_directory_args_compile"],
                "//conditions:default": [cc_toolchain_name + "_resource_directory_args"],
            }) + select({
                "@llvm//platforms/config:windows_x86_64_msvc": [
                    "@llvm//toolchain/args/windows/msvc:normalized_default_libs_for_runtime",
                    "@llvm//toolchain/args/windows/msvc:normalized_sdk_compile_args",
                ] + msvc_case_overlays,
                "@llvm//platforms/config:windows_aarch64_msvc": [
                    "@llvm//toolchain/args/windows/msvc:normalized_default_libs_for_runtime",
                    "@llvm//toolchain/args/windows/msvc:normalized_sdk_compile_args",
                ] + msvc_case_overlays,
                "//conditions:default": [],
            }),
        )

def declare_cc_toolchains(*, execs = SUPPORTED_EXECS):
    """Declares the LLVM prebuilt cc_toolchain implementations.

    Args:
        execs: List of (os, arch) tuples describing exec platforms.
    """
    _declare_cc_toolchains(execs = execs)

def declare_native_cc_toolchain(*, exec_os, exec_cpu):
    """Declare a Bazel 8 Linux-target implementation at its compiler archive root.

    Args:
        exec_os: OS of the installed compiler executable.
        exec_cpu: CPU of the installed compiler executable.
    """
    _declare_cc_toolchains(execs = [(exec_os, exec_cpu)], native_tool_paths = True)

def declare_toolchains(*, execs = SUPPORTED_EXECS, targets = SUPPORTED_TARGETS):
    """Declares the toolchain() targets for the LLVM prebuilt compiler and runtimes.

    Args:
        execs: List of (os, arch) tuples describing exec platforms.
        targets: List of (os, arch) tuples describing target platforms.
    """
    for (exec_os, exec_cpu) in execs:
        cc_toolchain_name = _cc_toolchain_name(exec_os, exec_cpu)
        for (target_os, target_cpu) in targets:
            implementation = cc_toolchain_name
            if target_os == "linux" and not bazel_features.cc.supports_starlarkified_toolchains:
                # Only Linux needs the native DWP path. Keep other native
                # targets and all Bazel 9 implementations in their old layout.
                implementation = platform_resource_dir(exec_os, exec_cpu).relative(":" + cc_toolchain_name)
            target_settings = ["@llvm//toolchain:bootstrap_stage0_prebuilt_seed"]
            if target_os == "macos" and exec_os != "macos":
                target_settings.append("@llvm//config:darwin_lld_linker")
            if target_os == "windows":
                target_settings.append("@llvm//platforms/config:windows_" + target_cpu + "_mingw_compatible")

            native.toolchain(
                name = exec_os + "_" + exec_cpu + "_to_" + target_os + "_" + target_cpu,
                exec_compatible_with = [
                    "@platforms//cpu:" + exec_cpu,
                    "@platforms//os:" + exec_os,
                ],
                target_compatible_with = [
                    "@platforms//cpu:" + target_cpu,
                    "@platforms//os:" + target_os,
                ],
                target_settings = target_settings,
                toolchain = implementation,
                toolchain_type = "@bazel_tools//tools/cpp:toolchain_type",
                visibility = ["//visibility:public"],
            )

            if target_os == "windows" and (exec_os, exec_cpu) in MSVC_TARGET_STAGE0_SUPPORTED_EXECS:
                native.toolchain(
                    name = exec_os + "_" + exec_cpu + "_to_" + target_os + "_" + target_cpu + "_msvc",
                    exec_compatible_with = [
                        "@platforms//cpu:" + exec_cpu,
                        "@platforms//os:" + exec_os,
                    ],
                    target_compatible_with = [
                        "@platforms//cpu:" + target_cpu,
                        "@platforms//os:" + target_os,
                    ],
                    target_settings = [
                        "@llvm//toolchain:bootstrap_stage0_prebuilt_seed",
                        "@llvm//platforms/config:windows_" + target_cpu + "_msvc",
                    ],
                    toolchain = cc_toolchain_name,
                    toolchain_type = "@bazel_tools//tools/cpp:toolchain_type",
                    visibility = ["//visibility:public"],
                )

    # Attach libc++ to user targets through the runtime toolchain in Bazel 9+.
    # Runtime builds must not depend on this toolchain themselves. WASI and
    # bare-metal platforms match the default libc++ constraint value, but have
    # no hermetic C++ standard library.
    if bazel_features.cc.cc_common_is_in_rules_cc:
        cxxstdlib_oses = {
            target_os: None
            for (target_os, _) in targets
            if target_os not in ["none", "wasi"]
        }
        for target_os in cxxstdlib_oses:
            native.toolchain(
                name = "cc_runtimes_" + target_os,
                target_compatible_with = [
                    "@platforms//os:" + target_os,
                    "@llvm//constraints/cxxstdlib:libcxx",
                ],
                target_settings = ["@llvm//toolchain:runtimes_all"],
                toolchain = "@llvm//toolchain/cc_runtimes:runtimes",
                # This is the defining target; rules_cc 0.2.25 has no alias for it.
                toolchain_type = "@bazel_tools//tools/cpp:cc_runtimes_toolchain_type",
                visibility = ["//visibility:public"],
            )
