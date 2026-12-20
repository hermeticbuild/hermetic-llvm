"""Clang action tools for the Cosmopolitan application and runtime builds."""

load("@bazel_lib//lib:copy_to_directory.bzl", "copy_to_directory")
load("@llvm//runtimes:module_map.bzl", "include_path")
load("@rules_cc//cc/toolchains:args.bzl", "cc_args")
load("@rules_cc//cc/toolchains:tool.bzl", "cc_tool")
load("@rules_cc//cc/toolchains:tool_map.bzl", "cc_tool_map")
load("//:directory.bzl", "directory_info")
load("//runtimes/cosmo:host_tools.bzl", "APE_LOADERS")

def cosmo_intrinsics(src):
    # Cosmopolitan defines max_align_t and other C types in normalize.inc.
    # Its bundled arm_neon.h and immintrin.h depend on Clang 23 builtins.
    copy_to_directory(
        name = "cosmo_intrinsics_files",
        srcs = [src],
        root_paths = ["**/include"],
        include_external_repositories = ["**"],
        include_srcs_patterns = [
            "arm_*.h",
            "*intrin.h",
            "__wmmintrin_*.h",
            "velintrin_*.h",
            "cpuid.h",
            "mm3dnow.h",
            "mm_malloc.h",
        ],
        tags = ["manual"],
    )
    directory_info(
        name = "cosmo_intrinsics",
        src = ":cosmo_intrinsics_files",
        visibility = ["//visibility:public"],
    )

    cc_args(
        name = "cosmo_intrinsic_args",
        actions = ["@llvm//toolchain:source_compile_actions"],
        env = {"COSMO_INTRINSICS": "{headers}"},
        format = {"headers": ":cosmo_intrinsics"},
        data = [":cosmo_intrinsics"],
        allowlist_include_directories = [":cosmo_intrinsics"],
        visibility = ["//visibility:public"],
    )

def cosmo_tool_map(name, *, loader, clang, clangxx, base_tools, bootstrap = False):
    for tool, compiler in [("clang", clang), ("clang++", clangxx)]:
        files = {
            "COSMO_APE_LOADER": loader,
            "COSMO_CLANG": compiler,
        }
        if not bootstrap:
            files["COSMO_FIXUPOBJ"] = Label("//prebuilt/cosmo:exec_fixupobj")
            files["COSMO_TLSCC"] = Label("//prebuilt/cosmo:exec_tlscc")
        cc_tool(
            name = name + "/" + tool,
            src = Label("//runtimes/cosmo:driver.sh"),
            data = files.values(),
            env = {"COSMO_FIXUPOBJ": "-", "COSMO_TLSCC": "-"} | {var: "{" + var + "}" for var in files},
            format = files,
        )

    cc_tool_map(
        name = name,
        tools = base_tools | {
            "@rules_cc//cc/toolchains/actions:assembly_actions": name + "/clang",
            "@rules_cc//cc/toolchains/actions:c_compile": name + "/clang",
            "@rules_cc//cc/toolchains/actions:objc_compile": name + "/clang",
            "@rules_cc//cc/toolchains/actions:link_executable_actions": name + "/clang++",
            "@rules_cc//cc/toolchains/actions:cpp_header_parsing": name + "/clang++",
            "@llvm//toolchain:cpp_compile_actions_without_header_parsing": name + "/clang++",
        },
        visibility = ["//visibility:public"],
    )

def cosmo_tools(**kwargs):
    """Declares both tool maps and the SDK headers for the module map."""
    for name, bootstrap in [("cosmo_tools", False), ("cosmo_bootstrap_tools", True)]:
        cosmo_tool_map(
            name,
            bootstrap = bootstrap,
            **kwargs
        )
    include_path(
        name = "cosmo_target_headers",
        srcs = select({
            "@llvm//config:nostdincxx_enabled": [],
            "//conditions:default": ["@llvm//runtimes/cosmo:cxx_headers"],
        }) + [":cosmo_intrinsics", "@llvm//runtimes/cosmo:c_headers"],
    )

def declare_cosmo_toolchains(prefix, *, exec_os, exec_cpu, target_cpus, toolchain, target_setting):
    if not target_cpus or (exec_os, exec_cpu) not in APE_LOADERS:
        return

    # Cross-compilation also builds the SDK tools for exec_cpu.
    for cpu in {cpu: None for cpu in list(target_cpus) + [exec_cpu]}:
        native.toolchain(
            name = prefix + "_to_cosmo_" + cpu,
            exec_compatible_with = [
                "@platforms//cpu:" + exec_cpu,
                "@platforms//os:" + exec_os,
            ],
            target_compatible_with = [
                "@platforms//cpu:" + cpu,
                "@llvm//constraints/libc:cosmo",
            ],
            target_settings = [target_setting],
            toolchain = toolchain,
            toolchain_type = "@bazel_tools//tools/cpp:toolchain_type",
            visibility = ["//visibility:public"],
        )
