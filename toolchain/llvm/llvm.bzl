load("@bazel_features//:features.bzl", "bazel_features")
load("@llvm//runtimes:module_map.bzl", "include_path", "module_map")
load("@rules_cc//cc/toolchains:tool.bzl", "cc_tool")
load("@rules_cc//cc/toolchains:tool_map.bzl", "cc_tool_map")
load("//:directory.bzl", "headers_directory")
load(":component_tools.bzl", "component_tools")

_VALIDATE_STATIC_LIBRARY_TOOL = {
    "@rules_cc//cc/toolchains/actions:validate_static_library": ":static_library_validator",
} if bazel_features.cc.supports_starlarkified_toolchains else {}

def declare_llvm_targets(*, exec_os, exec_cpu, suffix = "", resource_dir_repo = ""):
    """Declares the Bazel interface of one installed LLVM distribution.

    The bin/* tools and lib/clang/* resource headers below come from the same
    archive and must remain coupled. These targets provide the downloaded
    Stage 0 compiler used to build Stage 1, as well as ordinary prebuilt
    toolchains. Source-built stages declare the analogous tools and install
    their matching source resource headers in //toolchain/bootstrap.

    Args:
        exec_os: Operating system the installed binaries run on.
        exec_cpu: CPU the installed binaries run on.
        suffix: Executable suffix of the installed binaries.
        resource_dir_repo: Repository holding the release's headers-only
            resource directory, or empty to use the one in this archive.
    """

    # This is never the LLVM source tree being compiled.
    if resource_dir_repo:
        # Every compiler of the release shares the same resource directory, so
        # the paths recorded in debug info, dependency files and module maps
        # do not name the execution platform.
        native.alias(
            name = "builtin_resource_dir",
            actual = "@{}//:builtin_resource_dir".format(resource_dir_repo),
            visibility = ["//visibility:public"],
        )

        native.alias(
            name = "builtin_resource_include_dir",
            actual = "@{}//:builtin_resource_include_dir".format(resource_dir_repo),
            visibility = ["//visibility:public"],
        )
    else:
        # Model the resource directory already installed beside this archive's
        # compiler binaries.
        headers_directory(
            name = "builtin_resource_dir",
            # Grab whichever version-specific dir is there.
            path = native.glob(["lib/clang/*"], exclude_directories = 0)[0],
            visibility = ["//visibility:public"],
        )

        headers_directory(
            name = "builtin_resource_include_dir",
            path = native.glob(["lib/clang/*/include"], exclude_directories = 0)[0],
            visibility = ["//visibility:public"],
        )

    # The root covers non-header compiler resources recorded in dependency
    # files, such as sanitizer ignorelists under share/. The include child is
    # the actual builtin header search path exposed to toolchain consumers.
    builtin_resource_allowlist_directories = [
        ":builtin_resource_dir",
        ":builtin_resource_include_dir",
    ]

    # Convenient exports
    native.exports_files(native.glob(["bin/*"]))

    native.filegroup(
        name = "llvm_bin_directory",
        srcs = ["bin"],
    )

    native.filegroup(
        name = "clangxx_file",
        srcs = ["bin/clang++" + suffix],
    )

    native.filegroup(
        name = "dsymutil_file",
        srcs = ["bin/dsymutil" + suffix],
    )

    native.filegroup(
        name = "strip_file",
        srcs = ["bin/llvm-strip" + suffix],
    )

    cc_tool(
        name = "header_parser",
        src = "@llvm//tools/internal:header-parser",
        data = [
            ":builtin_resource_dir",
            ":clangxx_file",
        ],
        env = {
            "LLVM_CLANGXX": "{clangxx}",
        },
        format = {
            "clangxx": ":clangxx_file",
        },
        allowlist_include_directories = builtin_resource_allowlist_directories,
    )

    cc_tool(
        name = "static_library_validator",
        src = "@llvm//tools/internal:static-library-validator",
        data = [
            "bin/c++filt" + suffix,
            "bin/llvm-nm" + suffix,
        ],
        env = {
            "LLVM_CXXFILT": "{cxxfilt}",
            "LLVM_NM": "{llvm_nm}",
        },
        format = {
            "cxxfilt": "bin/c++filt" + suffix,
            "llvm_nm": "bin/llvm-nm" + suffix,
        },
    )

    cc_tool(
        name = "def_file_generator",
        src = "@llvm//tools/def_file_generator",
        data = ["bin/llvm-nm" + suffix],
        env = {"LLVM_NM": "{llvm_nm}"},
        format = {"llvm_nm": "bin/llvm-nm" + suffix},
    )

    cc_tool(
        name = "mingw_def_file_generator",
        src = "@llvm//tools/def_file_generator",
        data = ["bin/llvm-nm" + suffix],
        env = {
            "DEF_FILE_GENERATOR_ABI": "gnu",
            "LLVM_NM": "{llvm_nm}",
        },
        format = {"llvm_nm": "bin/llvm-nm" + suffix},
    )

    TOOLS_WITHOUT_LINKER = {
        "@rules_cc//cc/toolchains/actions:assembly_actions": ":clang",
        "@rules_cc//cc/toolchains/actions:c_compile": ":clang",
        "@rules_cc//cc/toolchains/actions:gcov": ":gcov",
        "@rules_cc//cc/toolchains/actions:llvm_cov": ":llvm-cov",
        "@rules_cc//cc/toolchains/actions:llvm_profdata": ":llvm-profdata",
        "@rules_cc//cc/toolchains/actions:objc_compile": ":clang",
        "@llvm//toolchain:cpp_compile_actions_without_header_parsing": ":clang++",
        "@rules_cc//cc/toolchains/actions:objcopy_embed_data": ":llvm-objcopy",
        "@rules_cc//cc/toolchains/actions:dwp": ":llvm-dwp",
        "@rules_cc//cc/toolchains/actions:strip": ":llvm-strip",
    }
    BASE_TOOLS = TOOLS_WITHOUT_LINKER | {
        "@rules_cc//cc/toolchains/actions:link_actions": ":lld",
    }
    PATH_MAPPED_STAGED_TOOLS = {
        action: tool
        for action, tool in BASE_TOOLS.items()
        if action != "@llvm//toolchain:cpp_compile_actions_without_header_parsing"
    } | {
        "@rules_cc//cc/toolchains/actions:assembly_actions": ":path_mapped_clang",
        "@rules_cc//cc/toolchains/actions:c_compile": ":path_mapped_clang",
        "@rules_cc//cc/toolchains/actions:objc_compile": ":path_mapped_clang",
        "@rules_cc//cc/toolchains/actions:clif_match": ":path_mapped_clang++",
        "@rules_cc//cc/toolchains/actions:cpp_compile": ":path_mapped_clang++",
        "@rules_cc//cc/toolchains/actions:objcpp_compile": ":path_mapped_clang++",
        "@llvm//toolchain:unmapped_staged_cpp_compile_actions": ":clang++",
    }
    UEFI_TOOLS_WITHOUT_LINKER = TOOLS_WITHOUT_LINKER | {
        "@rules_cc//cc/toolchains/actions:assembly_actions": ":uefi-clang",
        "@rules_cc//cc/toolchains/actions:c_compile": ":uefi-clang",
        "@rules_cc//cc/toolchains/actions:objc_compile": ":uefi-clang",
        "@llvm//toolchain:cpp_compile_actions_without_header_parsing": ":uefi-clang++",
    }

    COMPLETE_ONLY_TOOLS = {
        "@rules_cc//cc/toolchains/actions:cpp_header_parsing": ":header_parser",
    } | _VALIDATE_STATIC_LIBRARY_TOOL

    component_tools(
        name = "wasi_component_tools_for_runtime",
        exec_os = exec_os,
        exec_cpu = exec_cpu,
        clang = "bin/clang++" + suffix,
        wasm_ld = "bin/wasm-ld" + suffix,
        base_tools = BASE_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-ar",
        },
        complete_only_tools = COMPLETE_ONLY_TOOLS,
    )

    cc_tool_map(
        name = "default_tools",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-ar",
        },
        visibility = ["//visibility:public"],
    )

    # MSVC ABI actions use the CL/LINK dialect directly. Keep this map separate
    # from MinGW so target ABI, never execution OS, selects the personality.
    MSVC_CONSTRUCTION_TOOLS = {
        "@rules_cc//cc/toolchains/actions:assemble": ":msvc-assembler",
        "@rules_cc//cc/toolchains/actions:c_compile": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:cpp_compile": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:linkstamp_compile": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:lto_backend": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:preprocess_assemble": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:cpp_header_parsing": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-lib",
        "@rules_cc//cc/toolchains/actions:cpp_link_executable": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:cpp_link_dynamic_library": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:cpp_link_nodeps_dynamic_library": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:objc_executable": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:lto_index_for_executable": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:lto_index_for_dynamic_library": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:lto_index_for_nodeps_dynamic_library": ":clang-cl",
        "@rules_cc//cc/toolchains/actions:strip": ":llvm-strip",
    }

    MSVC_COMPLETE_TOOLS = MSVC_CONSTRUCTION_TOOLS | {
        "@rules_cc//cc/toolchains/actions:generate_def_file": ":def_file_generator",
    } | _VALIDATE_STATIC_LIBRARY_TOOL

    cc_tool_map(
        name = "complete_tools_for_msvc",
        tools = MSVC_COMPLETE_TOOLS,
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "construction_tools_for_msvc",
        tools = MSVC_CONSTRUCTION_TOOLS,
        visibility = ["//visibility:public"],
    )

    native.alias(
        name = "tools_for_msvc_for_runtime",
        actual = select({
            "@llvm//toolchain:runtimes_all": ":complete_tools_for_msvc",
            "//conditions:default": ":construction_tools_for_msvc",
        }),
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "uefi_tools",
        tools = UEFI_TOOLS_WITHOUT_LINKER | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-ar",
            "@rules_cc//cc/toolchains/actions:link_actions": ":uefi-clang++",
        },
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "tools_with_interface_libraries",
        tools = TOOLS_WITHOUT_LINKER | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:link_executable_actions": ":lld",
            "@rules_cc//cc/toolchains/actions:dynamic_library_link_actions": ":link-wrapper",
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-ar",
        },
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "staged_default_tools",
        tools = BASE_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-ar",
        },
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "path_mapped_staged_default_tools",
        tools = PATH_MAPPED_STAGED_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-ar",
        },
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "staged_tools_with_libtool",
        tools = PATH_MAPPED_STAGED_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-libtool-darwin",
        },
        visibility = ["//visibility:public"],
    )

    native.alias(
        name = "default_tools_for_runtime",
        actual = select({
            "@llvm//toolchain:runtimes_all": ":default_tools",
            "//conditions:default": ":staged_default_tools",
        }),
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "tools_for_mingw",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-ar",
            "@rules_cc//cc/toolchains/actions:generate_def_file": ":mingw_def_file_generator",
        },
        visibility = ["//visibility:public"],
    )

    native.alias(
        name = "tools_for_mingw_for_runtime",
        actual = select({
            "@llvm//toolchain:runtimes_all": ":tools_for_mingw",
            "//conditions:default": ":staged_default_tools",
        }),
        visibility = ["//visibility:public"],
    )

    native.alias(
        name = "tools_with_libtool_for_runtime",
        actual = select({
            "@llvm//toolchain:runtimes_all": ":tools_with_libtool",
            "//conditions:default": ":staged_tools_with_libtool",
        }),
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "tools_with_libtool",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-libtool-darwin",
        },
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "tools_with_dsym",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:link_actions": ":link-wrapper",
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-ar",
        },
        visibility = ["//visibility:public"],
    )

    cc_tool_map(
        name = "tools_with_dsym_and_libtool",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:link_actions": ":link-wrapper",
            "@rules_cc//cc/toolchains/actions:ar_actions": ":llvm-libtool-darwin",
        },
        visibility = ["//visibility:public"],
    )

    cc_tool(
        name = "clang",
        src = "bin/clang" + suffix,
        data = [
            ":builtin_resource_dir",
        ],
        capabilities = ["@rules_cc//cc/toolchains/capabilities:supports_pic"],
        allowlist_include_directories = builtin_resource_allowlist_directories,
    )

    cc_tool(
        name = "clang++",
        src = "bin/clang++" + suffix,
        data = [
            ":builtin_resource_dir",
        ],
        capabilities = ["@rules_cc//cc/toolchains/capabilities:supports_pic"],
        allowlist_include_directories = builtin_resource_allowlist_directories,
    )

    # Without path variable patterns, rules_cc passes include directories as
    # unmapped strings. Compiles on Windows use a param file, which Bazel also
    # passes by its unmapped path before
    # https://github.com/bazelbuild/bazel/commit/682fe1bf167e0a4f2931a23c362b0cdc465e66ec.
    if bazel_features.cc.supports_path_variable_patterns and exec_os != "windows":
        path_mapping_tags = ["supports-path-mapping"]
    else:
        path_mapping_tags = []

    cc_tool(
        name = "path_mapped_clang",
        src = "bin/clang" + suffix,
        data = [
            ":builtin_resource_dir",
        ],
        capabilities = ["@rules_cc//cc/toolchains/capabilities:supports_pic"],
        allowlist_include_directories = builtin_resource_allowlist_directories,
        tags = path_mapping_tags,
    )

    cc_tool(
        name = "path_mapped_clang++",
        src = "bin/clang++" + suffix,
        data = [
            ":builtin_resource_dir",
        ],
        capabilities = ["@rules_cc//cc/toolchains/capabilities:supports_pic"],
        allowlist_include_directories = builtin_resource_allowlist_directories,
        tags = path_mapping_tags,
    )

    cc_tool(
        name = "clang-cl",
        src = "bin/clang-cl" + suffix,
        data = [
            ":builtin_resource_dir",
            "bin/lld-link" + suffix,
        ],
        capabilities = [
            "@rules_cc//cc/toolchains/capabilities:has_configured_linker_path",
            "@rules_cc//cc/toolchains/capabilities:supports_dynamic_linker",
            "@rules_cc//cc/toolchains/capabilities:supports_interface_shared_libraries",
        ],
        env = {
            # Presence suppresses clang-cl's Visual Studio library probing;
            # /lldignoreenv prevents the child linker from consuming it.
            "LIB": "__hermetic_llvm_empty_lib__",
        },
        allowlist_include_directories = builtin_resource_allowlist_directories,
    )

    # Assembles MASM (.asm) sources with llvm-ml and all others with clang-cl.
    cc_tool(
        name = "msvc-assembler",
        src = "@llvm//tools/internal:msvc-assembler",
        data = [
            ":builtin_resource_dir",
            "bin/clang-cl" + suffix,
            "bin/llvm-ml" + suffix,
        ],
        env = {
            "LIB": "__hermetic_llvm_empty_lib__",
            "LLVM_CLANG_CL": "{clang_cl}",
            "LLVM_ML": "{llvm_ml}",
        },
        format = {
            "clang_cl": "bin/clang-cl" + suffix,
            "llvm_ml": "bin/llvm-ml" + suffix,
        },
        allowlist_include_directories = builtin_resource_allowlist_directories,
    )

    # The Windows ABI used by UEFI does not support Clang's -fPIC option.
    # Keep these tools separate so the regular hosted toolchains retain their
    # supports_pic capability.
    cc_tool(
        name = "uefi-clang",
        src = "bin/clang" + suffix,
        data = [
            ":builtin_resource_dir",
        ],
        allowlist_include_directories = [":builtin_resource_dir"],
    )

    cc_tool(
        name = "uefi-clang++",
        src = "bin/clang++" + suffix,
        data = [
            "bin/lld-link" + suffix,
            ":builtin_resource_dir",
        ],
        allowlist_include_directories = [":builtin_resource_dir"],
    )

    cc_tool(
        name = "lld",
        src = "bin/clang++" + suffix,
        data = [
            "bin/ld.lld" + suffix,
            "bin/ld64.lld" + suffix,
            "bin/lld" + suffix,
            "bin/wasm-ld" + suffix,
        ],
        capabilities = ["@rules_cc//cc/toolchains/capabilities:supports_start_end_lib"],
    )

    cc_tool(
        name = "link-wrapper",
        src = "@llvm//tools/internal:link-wrapper",
        data = [
            ":clangxx_file",
            ":dsymutil_file",
            ":strip_file",
            "bin/ld.lld" + suffix,
            "bin/ld64.lld" + suffix,
            "bin/lld" + suffix,
            "bin/llvm-ifs" + suffix,
            "bin/llvm-nm" + suffix,
            "bin/llvm-readtapi" + suffix,
            "bin/wasm-ld" + suffix,
        ],
        capabilities = [
            "@rules_cc//cc/toolchains/capabilities:has_configured_linker_path",
            "@rules_cc//cc/toolchains/capabilities:supports_interface_shared_libraries",
            "@rules_cc//cc/toolchains/capabilities:supports_start_end_lib",
        ],
        env = {
            "COMPILER_PATH": "{llvm_bin}/llvm-",
            "LLVM_CLANGXX": "{clangxx}",
            "LLVM_DSYMUTIL": "{dsymutil}",
            "LLVM_IFS": "{llvm_ifs}",
            "LLVM_NM": "{llvm_nm}",
            "LLVM_READTAPI": "{llvm_readtapi}",
            "LLVM_STRIP": "{strip}",
        },
        format = {
            "clangxx": ":clangxx_file",
            "dsymutil": ":dsymutil_file",
            "llvm_bin": ":llvm_bin_directory",
            "llvm_ifs": "bin/llvm-ifs" + suffix,
            "llvm_nm": "bin/llvm-nm" + suffix,
            "llvm_readtapi": "bin/llvm-readtapi" + suffix,
            "strip": ":strip_file",
        },
    )

    cc_tool(
        name = "llvm-ar",
        src = "bin/llvm-ar" + suffix,
    )

    cc_tool(
        name = "llvm-lib",
        src = "bin/llvm-lib" + suffix,
        # Input lookup must not fall back to ambient Visual Studio libraries.
        env = {"LIB": "__hermetic_llvm_empty_lib__"},
    )

    cc_tool(
        name = "llvm-libtool-darwin",
        src = "bin/llvm-libtool-darwin" + suffix,
    )

    cc_tool(
        name = "llvm-objcopy",
        src = "bin/llvm-objcopy" + suffix,
    )

    cc_tool(
        name = "llvm-dwp",
        src = "bin/llvm-dwp" + suffix,
    )

    cc_tool(
        name = "gcov",
        src = "bin/gcov" + suffix,
    )

    cc_tool(
        name = "llvm-cov",
        src = "bin/llvm-cov" + suffix,
    )

    cc_tool(
        name = "llvm-profdata",
        src = "bin/llvm-profdata" + suffix,
    )

    cc_tool(
        name = "llvm-strip",
        src = "bin/llvm-strip" + suffix,
        # TODO: Remove this once rules_cc includes validate_static_library in
        # all_files, or cc_static_library uses the validate action's files
        # directly. This hangs validator files off strip because strip is an
        # exec-configured tool already included in rules_cc 0.2.18's legacy
        # file groups.
        data = select({
            "@llvm//toolchain:runtimes_all": [
                "@llvm//tools/internal:static-library-validator",
            ],
            "//conditions:default": [],
        }) + [
            "bin/c++filt" + suffix,
            "bin/llvm-nm" + suffix,
            "bin/gcov" + suffix,
            "bin/llvm-cov" + suffix,
            "bin/llvm-profdata" + suffix,
        ],
    )

    include_path(
        name = "macos_target_headers",
        srcs = [
            ":builtin_resource_include_dir",
            "@macos_sdk//sysroot",
            "@llvm//sanitizers:sanitizers_headers_include_search_directory",
            # Match the libc++ include paths.
            "@llvm//runtimes/cxxstdlib:public_headers_directory",
            "@llvm//runtimes/cxxstdlib:detail_headers_directory",
        ],
    )

    # This must match //toolchain:linux_toolchain_args
    include_path(
        name = "linux_target_headers",
        srcs = [
            ":builtin_resource_include_dir",
        ] + select({
            "@llvm//toolchain:runtimes_all": [
                "@llvm//runtimes/cxxstdlib:default_headers",
            ],
            "//conditions:default": [],
        }) + [
            "@kernel_headers//:kernel_headers_directory",
            "@llvm//sanitizers:sanitizers_headers_include_search_directory",
        ] + select({
            "@llvm//platforms/config:musl": [
                "@llvm//runtimes/musl:musl_headers_include_search_directory",
            ],
            "@llvm//platforms/config:gnu": [
                "@llvm//runtimes/glibc:glibc_headers_include_search_directory",
            ],
        }),
    )

    # This must match //toolchain:windows_toolchain_args.
    include_path(
        name = "windows_target_headers",
        srcs = [
            ":builtin_resource_include_dir",
        ] + select({
            "@llvm//toolchain:runtimes_all": [
                "@llvm//runtimes/cxxstdlib:default_headers",
            ],
            "//conditions:default": [],
        }) + [
            "@mingw//:mingw_generated_headers_crt_directory",
            "@mingw//:mingw_w64_headers_include_directory",
            "@mingw//:mingw_w64_headers_crt_directory",
            "@mingw//:mingw_w64_winpthreads_include_directory",
        ],
    )

    include_path(
        name = "uefi_target_headers",
        srcs = [
            ":builtin_resource_dir",
        ] + select({
            "@llvm//toolchain:runtimes_all": [
                "@llvm//runtimes/cxxstdlib:default_headers",
            ],
            "//conditions:default": [],
        }),
    )

    include_path(
        name = "wasm_target_headers",
        srcs = [
            ":builtin_resource_include_dir",
        ],
    )

    include_path(
        name = "wasi_target_headers",
        srcs = [":builtin_resource_include_dir"] + select({
            "@llvm//toolchain:runtimes_all": ["@llvm//runtimes/wasi:wasi_headers_include_search_directory"],
            "@llvm//toolchain:runtimes_stage1_hosted": ["@llvm//runtimes/wasi:wasi_headers_include_search_directory"],
            "//conditions:default": [],
        }),
    )

    module_map(
        name = "module_map",
        include_path = select({
            "@platforms//os:macos": ":macos_target_headers",
            "@platforms//os:linux": ":linux_target_headers",
            "@platforms//os:windows": ":windows_target_headers",
            "@platforms//os:uefi": ":uefi_target_headers",
            "@platforms//os:none": ":wasm_target_headers",
            "@platforms//os:wasi": ":wasi_target_headers",
        }),
        # The generator is built with the stage1_hosted toolchain, whose own
        # module map thus can't depend on it.
        generator = select({
            "@llvm//toolchain:runtimes_all": "@llvm//tools/internal:module-map-generator",
            "//conditions:default": None,
        }),
        visibility = ["//visibility:public"],
    )
