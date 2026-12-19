load("@bazel_features//:features.bzl", "bazel_features")
load("@bazel_skylib//rules/directory:subdirectory.bzl", "subdirectory")
load("@llvm_version//:version.bzl", "LLVM_VERSION_MAJOR")
load("@rules_cc//cc/toolchains:tool.bzl", "cc_tool")
load("@rules_cc//cc/toolchains:tool_map.bzl", "cc_tool_map")
load("//platforms:common.bzl", "COSMO_TARGET_CPUS", "MSVC_TARGET_BOOTSTRAP_SUPPORTED_EXECS", "SUPPORTED_TARGETS")
load("//runtimes/cosmo:host_tools.bzl", "APE_LOADERS")
load("//toolchain:cc_toolchain.bzl", "cc_toolchain")
load("//toolchain:merged_resource_directory.bzl", "merged_resource_directory")
load("//toolchain/args:resource_directory_args.bzl", "resource_directory_args")
load("//toolchain/llvm:component_tools.bzl", "component_tools")
load("//toolchain/llvm:cosmo_tools.bzl", "cosmo_intrinsics", "cosmo_tool_map", "declare_cosmo_toolchains")
load(":bootstrap_binary.bzl", "bootstrap_binary", "bootstrap_directory")

def _validate_static_library_tool(prefix):
    if not bazel_features.cc.supports_starlarkified_toolchains:
        return {}

    return {
        "@rules_cc//cc/toolchains/actions:validate_static_library": prefix + "/static-library-validator",
    }

def _exec_prefix(exec_os, exec_cpu):
    return "%s_%s" % (exec_os, exec_cpu)

def _exec_platform_name(exec_os, exec_cpu):
    return _exec_prefix(exec_os, exec_cpu) + "_platform"

def declare_exec_platforms():
    """Declares one platform per compiler for both @llvm and @llvm_toolchains."""
    for exec_os, exec_cpu in _default_execs(SUPPORTED_TARGETS):
        native.platform(
            name = _exec_platform_name(exec_os, exec_cpu),
            constraint_values = [
                "@platforms//cpu:" + exec_cpu,
                "@platforms//os:" + exec_os,
            ] + (["@llvm//constraints/libc:musl"] if exec_os == "linux" else []),
            visibility = ["//visibility:public"],
        )

def _bootstrap_cc_tool(prefix, tool, bootstrap_binary_kwargs, *, capabilities = [], data = [], env = {}, symlink = True, allowlist_include_directories = []):
    binary = prefix + "/bin/" + tool
    bootstrap_binary(
        name = binary,
        actual = "@llvm-project//llvm:llvm.stripped",
        symlink = symlink,
        **bootstrap_binary_kwargs
    )
    cc_tool(
        name = prefix + "/" + tool,
        src = binary,
        capabilities = capabilities,
        data = data,
        env = env,
        allowlist_include_directories = allowlist_include_directories,
    )

def _declare_resource_directory(name, destination, platform = None):
    bootstrap_directory(
        name = name,
        srcs = [
            "@llvm-project//clang:builtin_headers_files",
            "@llvm-project//compiler-rt:resource_share_files",
        ],
        platform = platform,
        destination = destination,
        replace_prefixes = {
            "clang/lib/Headers": "include",
            "compiler-rt/lib/*/": "share/",
        },
        subdirectories = ["include"],
    )

def declare_tool_map(exec_os, exec_cpu, prefix = None, fdo_profile = None, fdo_instrumented = False, cosmo_loader = None):
    if not prefix:
        prefix = _exec_prefix(exec_os, exec_cpu)

    platform = Label(":" + _exec_platform_name(exec_os, exec_cpu))
    bootstrap_binary_kwargs = {
        "fdo_profile": fdo_profile,
        "platform": platform,
        "fdo_instrumented": fdo_instrumented,
        "visibility": ["//visibility:public"],
    }

    TOOLS_WITHOUT_LINKER = {
        "@rules_cc//cc/toolchains/actions:assembly_actions": prefix + "/clang",
        "@rules_cc//cc/toolchains/actions:c_compile": prefix + "/clang",
        "@rules_cc//cc/toolchains/actions:gcov": prefix + "/gcov",
        "@rules_cc//cc/toolchains/actions:llvm_cov": prefix + "/llvm-cov",
        "@rules_cc//cc/toolchains/actions:llvm_profdata": prefix + "/llvm-profdata",
        "@rules_cc//cc/toolchains/actions:objc_compile": prefix + "/clang",
        "@llvm//toolchain:cpp_compile_actions_without_header_parsing": prefix + "/clang++",
        "@rules_cc//cc/toolchains/actions:dwp": prefix + "/llvm-dwp",
        "@rules_cc//cc/toolchains/actions:objcopy_embed_data": prefix + "/llvm-objcopy",
        "@rules_cc//cc/toolchains/actions:strip": prefix + "/llvm-strip",
    }
    BASE_TOOLS = TOOLS_WITHOUT_LINKER | {
        "@rules_cc//cc/toolchains/actions:link_actions": prefix + "/lld",
    }
    UEFI_TOOLS_WITHOUT_LINKER = TOOLS_WITHOUT_LINKER | {
        "@rules_cc//cc/toolchains/actions:assembly_actions": prefix + "/uefi-clang",
        "@rules_cc//cc/toolchains/actions:c_compile": prefix + "/uefi-clang",
        "@rules_cc//cc/toolchains/actions:objc_compile": prefix + "/uefi-clang",
        "@llvm//toolchain:cpp_compile_actions_without_header_parsing": prefix + "/uefi-clang++",
    }

    COMPLETE_ONLY_TOOLS = {
        "@rules_cc//cc/toolchains/actions:cpp_header_parsing": prefix + "/header-parser",
    } | _validate_static_library_tool(prefix)

    component_tools(
        name = prefix + "/wasi_component_tools_for_runtime",
        exec_os = exec_os,
        exec_cpu = exec_cpu,
        clang = prefix + "/bin/clang++",
        wasm_ld = prefix + "/bin/wasm-ld",
        base_tools = BASE_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-ar",
        },
        complete_only_tools = COMPLETE_ONLY_TOOLS,
    )

    cc_tool_map(
        name = prefix + "/default_tools",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-ar",
        },
    )

    MSVC_CONSTRUCTION_TOOLS = {
        "@rules_cc//cc/toolchains/actions:assemble": prefix + "/msvc-assembler",
        "@rules_cc//cc/toolchains/actions:c_compile": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:cpp_compile": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:linkstamp_compile": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:lto_backend": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:preprocess_assemble": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:cpp_header_parsing": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-lib",
        "@rules_cc//cc/toolchains/actions:cpp_link_executable": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:cpp_link_dynamic_library": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:cpp_link_nodeps_dynamic_library": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:objc_executable": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:lto_index_for_executable": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:lto_index_for_dynamic_library": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:lto_index_for_nodeps_dynamic_library": prefix + "/clang-cl",
        "@rules_cc//cc/toolchains/actions:llvm_profdata": prefix + "/llvm-profdata",
        "@rules_cc//cc/toolchains/actions:strip": prefix + "/llvm-strip",
    }

    MSVC_COMPLETE_TOOLS = MSVC_CONSTRUCTION_TOOLS | {
        "@rules_cc//cc/toolchains/actions:generate_def_file": prefix + "/def-file-generator",
    } | _validate_static_library_tool(prefix)

    cc_tool_map(
        name = prefix + "/complete_tools_for_msvc",
        tools = MSVC_COMPLETE_TOOLS,
    )

    cc_tool_map(
        name = prefix + "/construction_tools_for_msvc",
        tools = MSVC_CONSTRUCTION_TOOLS,
    )

    native.alias(
        name = prefix + "/tools_for_msvc_for_runtime",
        actual = select({
            "@llvm//toolchain:runtimes_all": prefix + "/complete_tools_for_msvc",
            "//conditions:default": prefix + "/construction_tools_for_msvc",
        }),
    )

    cc_tool_map(
        name = prefix + "/uefi_tools",
        tools = UEFI_TOOLS_WITHOUT_LINKER | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-ar",
            "@rules_cc//cc/toolchains/actions:link_actions": prefix + "/uefi-clang++",
        },
    )

    cc_tool_map(
        name = prefix + "/tools_with_interface_libraries",
        tools = TOOLS_WITHOUT_LINKER | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:link_executable_actions": prefix + "/lld",
            "@rules_cc//cc/toolchains/actions:dynamic_library_link_actions": prefix + "/link-wrapper",
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-ar",
        },
    )

    cc_tool_map(
        name = prefix + "/tools_with_libtool",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-libtool-darwin",
        },
    )

    cc_tool_map(
        name = prefix + "/tools_with_dsym",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:link_actions": prefix + "/link-wrapper",
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-ar",
        },
    )

    cc_tool_map(
        name = prefix + "/tools_with_dsym_and_libtool",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:link_actions": prefix + "/link-wrapper",
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-libtool-darwin",
        },
    )

    cc_tool_map(
        name = prefix + "/staged_default_tools",
        tools = BASE_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-ar",
        },
    )
    if cosmo_loader:
        cosmo_tool_map(
            name = prefix + "/cosmo_tools",
            loader = cosmo_loader,
            clang = prefix + "/bin/clang",
            clangxx = prefix + "/bin/clang++",
            base_tools = TOOLS_WITHOUT_LINKER | {
                "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-ar",
            },
        )

    cc_tool_map(
        name = prefix + "/staged_tools_with_libtool",
        tools = BASE_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-libtool-darwin",
        },
    )

    cc_tool_map(
        name = prefix + "/tools_for_mingw",
        tools = BASE_TOOLS | COMPLETE_ONLY_TOOLS | {
            "@rules_cc//cc/toolchains/actions:ar_actions": prefix + "/llvm-ar",
            "@rules_cc//cc/toolchains/actions:generate_def_file": prefix + "/mingw-def-file-generator",
        },
    )

    native.alias(
        name = prefix + "/tools_for_mingw_for_runtime",
        actual = select({
            "@llvm//toolchain:runtimes_all": prefix + "/tools_for_mingw",
            "//conditions:default": prefix + "/staged_default_tools",
        }),
    )

    native.alias(
        name = prefix + "/default_tools_for_runtime",
        actual = select({
            "@llvm//toolchain:runtimes_all": prefix + "/default_tools",
            "//conditions:default": prefix + "/staged_default_tools",
        }),
    )

    native.alias(
        name = prefix + "/tools_with_libtool_for_runtime",
        actual = select({
            "@llvm//toolchain:runtimes_all": prefix + "/tools_with_libtool",
            "//conditions:default": prefix + "/staged_tools_with_libtool",
        }),
    )

    # Keep compiler resources at the driver's default path, for tools that
    # fall back to it. Compile and link actions name the shared
    # :clang_resource_directory and the link tree built from it instead, and
    # allowlist those.
    _declare_resource_directory(
        name = prefix + "/clang_resource_directory",
        # TODO(zbarsky): Probably shouldn't force platform here.
        platform = platform,
        destination = prefix + "/lib/clang/{}".format(LLVM_VERSION_MAJOR),
    )

    _bootstrap_cc_tool(
        prefix,
        "clang",
        bootstrap_binary_kwargs,
        data = [
            prefix + "/clang_resource_directory",
        ],
        capabilities = ["@rules_cc//cc/toolchains/capabilities:supports_pic"],
    )

    _bootstrap_cc_tool(
        prefix,
        "clang++",
        bootstrap_binary_kwargs,
        # Copy instead of symlink so clang's InstalledDir matches the packaged tree.
        # This is crucial for properly locating the various linkers, since we don't use `-ld-path`.
        symlink = False,
        data = [
            prefix + "/clang_resource_directory",
        ],
        capabilities = ["@rules_cc//cc/toolchains/capabilities:supports_pic"],
    )

    _bootstrap_cc_tool(
        prefix,
        "clang-cl",
        bootstrap_binary_kwargs,
        # Copy so that InstalledDir contains the declared lld-link.
        symlink = False,
        data = [
            prefix + "/clang_resource_directory",
            prefix + "/bin/lld-link",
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
    )

    bootstrap_binary(
        name = prefix + "/bin/msvc-assembler",
        actual = "@llvm//tools/internal:msvc-assembler",
        **bootstrap_binary_kwargs
    )

    # Assembles MASM (.asm) sources with llvm-ml and all others with clang-cl.
    cc_tool(
        name = prefix + "/msvc-assembler",
        src = prefix + "/bin/msvc-assembler",
        data = [
            prefix + "/clang_resource_directory",
            prefix + "/bin/clang-cl",
            prefix + "/bin/llvm-ml",
        ],
        env = {
            "LIB": "__hermetic_llvm_empty_lib__",
            "LLVM_CLANG_CL": "{clang_cl}",
            "LLVM_ML": "{llvm_ml}",
        },
        format = {
            "clang_cl": prefix + "/bin/clang-cl",
            "llvm_ml": prefix + "/bin/llvm-ml",
        },
    )

    cc_tool(
        name = prefix + "/def-file-generator",
        src = "@llvm//tools/def_file_generator",
        data = [prefix + "/bin/llvm-nm"],
        env = {"LLVM_NM": "{llvm_nm}"},
        format = {"llvm_nm": prefix + "/bin/llvm-nm"},
    )

    cc_tool(
        name = prefix + "/mingw-def-file-generator",
        src = "@llvm//tools/def_file_generator",
        data = [prefix + "/bin/llvm-nm"],
        env = {
            "DEF_FILE_GENERATOR_ABI": "gnu",
            "LLVM_NM": "{llvm_nm}",
        },
        format = {"llvm_nm": prefix + "/bin/llvm-nm"},
    )

    cc_tool(
        name = prefix + "/uefi-clang",
        src = prefix + "/bin/clang",
        data = [prefix + "/clang_resource_directory"],
    )

    cc_tool(
        name = prefix + "/uefi-clang++",
        src = prefix + "/bin/clang++",
        data = [
            prefix + "/clang_resource_directory",
            prefix + "/bin/lld-link",
        ],
    )

    bootstrap_binary(
        name = prefix + "/bin/header-parser",
        actual = "@llvm//tools/internal:header-parser",
        **bootstrap_binary_kwargs
    )

    cc_tool(
        name = prefix + "/header-parser",
        src = prefix + "/bin/header-parser",
        data = [
            prefix + "/clang_resource_directory",
            prefix + "/bin/clang++",
        ],
        env = {
            "LLVM_CLANGXX": "{clangxx}",
        },
        format = {
            "clangxx": prefix + "/bin/clang++",
        },
    )

    for tool in [
        "llvm",
        "llvm-ifs",
        "llvm-ml",
        "llvm-nm",
        "llvm-readtapi",
    ]:
        bootstrap_binary(
            name = prefix + "/bin/" + tool,
            actual = "@llvm-project//llvm:llvm.stripped",
            **bootstrap_binary_kwargs
        )

    bootstrap_binary(
        name = prefix + "/bin/c++filt",
        actual = "@llvm-project//llvm:llvm.stripped",
        **bootstrap_binary_kwargs
    )

    bootstrap_binary(
        name = prefix + "/bin/dsymutil",
        actual = "@llvm-project//llvm:llvm.stripped",
        **bootstrap_binary_kwargs
    )

    bootstrap_binary(
        name = prefix + "/bin/static-library-validator",
        actual = "@llvm//tools/internal:static-library-validator",
        **bootstrap_binary_kwargs
    )

    cc_tool(
        name = prefix + "/static-library-validator",
        src = prefix + "/bin/static-library-validator",
        data = [
            prefix + "/bin/c++filt",
            prefix + "/bin/llvm-nm",
        ],
        env = {
            "LLVM_CXXFILT": "{cxxfilt}",
            "LLVM_NM": "{llvm_nm}",
        },
        format = {
            "cxxfilt": prefix + "/bin/c++filt",
            "llvm_nm": prefix + "/bin/llvm-nm",
        },
    )

    bootstrap_binary(
        name = prefix + "/bin/ld.lld",
        actual = "@llvm-project//llvm:llvm.stripped",
        **bootstrap_binary_kwargs
    )

    bootstrap_binary(
        name = prefix + "/bin/ld64.lld",
        actual = "@llvm-project//llvm:llvm.stripped",
        **bootstrap_binary_kwargs
    )

    bootstrap_binary(
        name = prefix + "/bin/lld",
        actual = "@llvm-project//llvm:llvm.stripped",
        **bootstrap_binary_kwargs
    )

    bootstrap_binary(
        name = prefix + "/bin/wasm-ld",
        actual = "@llvm-project//llvm:llvm.stripped",
        **bootstrap_binary_kwargs
    )

    # Both Clang drivers discover this linker beside the compiler.
    bootstrap_binary(
        name = prefix + "/bin/lld-link",
        actual = "@llvm-project//llvm:llvm.stripped",
        **bootstrap_binary_kwargs
    )

    cc_tool(
        name = prefix + "/lld",
        src = prefix + "/bin/clang++",
        data = [
            prefix + "/bin/ld.lld",
            prefix + "/bin/ld64.lld",
            prefix + "/bin/lld",
            prefix + "/bin/wasm-ld",
        ],
        capabilities = ["@rules_cc//cc/toolchains/capabilities:supports_start_end_lib"],
    )

    # Preserve the `-clang++` suffix for rustc's linker-flavor inference.
    bootstrap_binary(
        name = prefix + "/bin/link-wrapper-clang++",
        actual = "@llvm//tools/internal:link-wrapper",
        **bootstrap_binary_kwargs
    )

    cc_tool(
        name = prefix + "/link-wrapper",
        src = prefix + "/bin/link-wrapper-clang++",
        data = [
            prefix + "/bin/clang++",
            prefix + "/bin/dsymutil",
            prefix + "/bin/llvm-strip",
            prefix + "/bin/ld.lld",
            prefix + "/bin/ld64.lld",
            prefix + "/bin/lld",
            prefix + "/bin/llvm-ifs",
            prefix + "/bin/llvm-nm",
            prefix + "/bin/llvm-readtapi",
            prefix + "/bin/wasm-ld",
        ],
        capabilities = [
            "@rules_cc//cc/toolchains/capabilities:has_configured_linker_path",
            "@rules_cc//cc/toolchains/capabilities:supports_interface_shared_libraries",
            "@rules_cc//cc/toolchains/capabilities:supports_start_end_lib",
        ],
        env = {
            "COMPILER_PATH": "{llvm}-",
            "LLVM_CLANGXX": "{clangxx}",
            "LLVM_DSYMUTIL": "{dsymutil}",
            "LLVM_IFS": "{llvm_ifs}",
            "LLVM_NM": "{llvm_nm}",
            "LLVM_READTAPI": "{llvm_readtapi}",
            "LLVM_STRIP": "{strip}",
        },
        format = {
            "clangxx": prefix + "/bin/clang++",
            "dsymutil": prefix + "/bin/dsymutil",
            "llvm": prefix + "/bin/llvm",
            "llvm_ifs": prefix + "/bin/llvm-ifs",
            "llvm_nm": prefix + "/bin/llvm-nm",
            "llvm_readtapi": prefix + "/bin/llvm-readtapi",
            "strip": prefix + "/bin/llvm-strip",
        },
    )

    _bootstrap_cc_tool(
        prefix,
        "llvm-lib",
        bootstrap_binary_kwargs,
        env = {"LIB": "__hermetic_llvm_empty_lib__"},
    )

    for tool in [
        "llvm-ar",
        "llvm-libtool-darwin",
        "llvm-dwp",
        "gcov",
        "llvm-cov",
        "llvm-profdata",
        "llvm-objcopy",
    ]:
        _bootstrap_cc_tool(prefix, tool, bootstrap_binary_kwargs)

    _bootstrap_cc_tool(
        prefix,
        "llvm-strip",
        bootstrap_binary_kwargs,
        # TODO: Remove this once rules_cc includes validate_static_library in
        # all_files, or cc_static_library uses the validate action's files
        # directly. This hangs validator files off strip because strip is an
        # exec-configured tool already included in rules_cc 0.2.18's legacy
        # file groups.
        data = select({
            "@llvm//toolchain:runtimes_all": [
                prefix + "/bin/static-library-validator",
            ],
            "//conditions:default": [],
        }) + [
            prefix + "/bin/c++filt",
            prefix + "/bin/llvm-nm",
            # CcToolchainInfo.all_files only includes rules_cc's
            # LEGACY_FILE_GROUPS. Include llvm-profdata for
            # LLVMFDOProfileMerge.
            prefix + "/bin/llvm-profdata",
        ],
    )

def _default_execs(targets):
    return [
        (target_os, target_cpu)
        # Any supported target that can run a compiler is a supported exec.
        # If we can compile a compiler for that target, we can use that compiler
        # to compile for any other target.
        for (target_os, target_cpu) in targets
        if target_os not in ["none", "wasi"]
    ]

def _cc_toolchain_name(stage_name, exec_os, exec_cpu):
    return "%s_%s_%s_cc_toolchain" % (stage_name, exec_os, exec_cpu)

_STAGE_SETTINGS = [
    ("stage3", "@llvm//toolchain:bootstrap_stage3_lto_and_fdo_applied"),
    ("stage2", "@llvm//toolchain:bootstrap_stage2_lto_and_fdo_instrumented"),
    ("stage1", "@llvm//toolchain:bootstrap_stage1_from_source"),
]

def declare_cc_toolchains(*, execs = None, targets = SUPPORTED_TARGETS):
    """Declares the LLVM bootstrap cc_toolchain implementations.

    Args:
        execs: List of (os, arch) tuples describing exec platforms.
        targets: List of (os, arch) tuples used to derive default exec platforms.
    """
    if not execs:
        execs = _default_execs(targets)

    # Clang records the -resource-dir path in debug info, so compile actions
    # must name a directory whose path does not depend on the execution
    # platform. Its contents come from the same @llvm-project sources for every
    # exec platform and stage, so one directory, configured like the compile
    # action itself, serves all of them.
    _declare_resource_directory(
        name = "clang_resource_directory",
        destination = "resource_dir/lib/clang/{}".format(LLVM_VERSION_MAJOR),
    )

    subdirectory(
        name = "clang_resource_include_directory",
        parent = "clang_resource_directory",
        path = "include",
    )
    cosmo_intrinsics(":clang_resource_directory")

    for (exec_os, exec_cpu) in execs:
        exec_prefix = _exec_prefix(exec_os, exec_cpu)
        stage1_prefix = "stage1_" + exec_prefix
        stage2_prefix = "stage2_" + exec_prefix
        stage3_prefix = "stage3_" + exec_prefix
        msvc_case_overlays = [] if exec_os == "windows" else ["@llvm//toolchain/args/windows/msvc:case_overlays"]

        declare_tool_map(
            exec_os,
            exec_cpu,
            prefix = stage3_prefix,
            fdo_profile = "@llvm//toolchain/bootstrap/stage3:llvm_fdo_profdata",
        )
        declare_tool_map(
            exec_os,
            exec_cpu,
            prefix = stage2_prefix,
            fdo_instrumented = True,
        )
        loader = APE_LOADERS.get((exec_os, exec_cpu))
        declare_tool_map(
            exec_os,
            exec_cpu,
            prefix = stage1_prefix,
            cosmo_loader = loader,
        )

        for stage_name, tool_prefix in [
            ("stage3", stage3_prefix),
            ("stage2", stage2_prefix),
            ("stage1", stage1_prefix),
        ]:
            cc_toolchain_name = _cc_toolchain_name(stage_name, exec_os, exec_cpu)
            merged_resource_directory(
                name = cc_toolchain_name + "_resource_directory",
                # Only include/ and share/ are inherited, identical in every
                # stage and exec platform.
                parent = "clang_resource_directory",
                srcs = ["@llvm//runtimes:resource_directory"],
            )
            resource_directory_args(
                name = cc_toolchain_name + "_resource_directory_args",
                compile_directory = "clang_resource_directory",
                compile_include_directory = "clang_resource_include_directory",
                link_directory = cc_toolchain_name + "_resource_directory",
            )

            cosmo = {
                "@llvm//constraints/libc:cosmo": tool_prefix + "/cosmo_tools",
            } if loader and stage_name == "stage1" else {}

            # Even though `tool_map` has an exec transition, Bazel doesn't properly handle
            # binding a single `cc_toolchain` to multiple toolchains with different `exec_compatible_with`.
            # See https://github.com/bazelbuild/rules_cc/issues/299#issuecomment-2660340534
            cc_toolchain(
                name = cc_toolchain_name,
                supports_gnu_param_file_quoting = exec_os in ["linux", "macos"],
                requires_compiler_param_files = exec_os == "windows",
                extra_args = select({
                    "@llvm//constraints/libc:cosmo": [
                        ":cosmo_intrinsic_args",
                        cc_toolchain_name + "_resource_directory_args_compile",
                    ],
                    # UEFI has no runtimes to merge into a link directory, but
                    # its compiles still name the shared resource directory.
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
                tool_map = select(cosmo | {
                    "@llvm//platforms/config:wasi_components": ":%s/wasi_component_tools_for_runtime" % tool_prefix,
                    "@platforms//os:uefi": ":%s/uefi_tools" % tool_prefix,
                    "@llvm//platforms/config:windows_x86_64_msvc": ":%s/tools_for_msvc_for_runtime" % tool_prefix,
                    "@llvm//platforms/config:windows_aarch64_msvc": ":%s/tools_for_msvc_for_runtime" % tool_prefix,
                    "@llvm//platforms/config:windows_x86_64_mingw_compatible": ":%s/tools_for_mingw_for_runtime" % tool_prefix,
                    "@llvm//platforms/config:windows_aarch64_mingw_compatible": ":%s/tools_for_mingw_for_runtime" % tool_prefix,
                    "@llvm//toolchain:linux_complete": ":%s/tools_with_interface_libraries" % tool_prefix,
                    "@llvm//toolchain:macos_complete_with_libtool": ":%s/tools_with_dsym_and_libtool" % tool_prefix,
                    "@llvm//toolchain:macos_complete": ":%s/tools_with_dsym" % tool_prefix,
                    "@rules_cc//cc/toolchains/args/archiver_flags:use_libtool_on_apple_setting": ":%s/tools_with_libtool_for_runtime" % tool_prefix,
                    "//conditions:default": ":%s/default_tools_for_runtime" % tool_prefix,
                }),
            )

def declare_toolchains(*, execs = None, targets = SUPPORTED_TARGETS, cosmo_targets = COSMO_TARGET_CPUS):
    """Declares toolchain() targets for the bootstrap cc_toolchains in this package.

    Args:
        execs: List of (os, arch) tuples describing exec platforms.
        targets: List of (os, arch) tuples describing target platforms.
        cosmo_targets: Cosmopolitan target CPUs for Stage 1.
    """
    if not execs:
        execs = _default_execs(targets)

    for (exec_os, exec_cpu) in execs:
        for stage_name, target_setting in _STAGE_SETTINGS:
            if stage_name == "stage1":
                declare_cosmo_toolchains(
                    "stage1_" + _exec_prefix(exec_os, exec_cpu),
                    exec_os = exec_os,
                    exec_cpu = exec_cpu,
                    target_cpus = cosmo_targets,
                    toolchain = _cc_toolchain_name(stage_name, exec_os, exec_cpu),
                    target_setting = target_setting,
                )
            for (target_os, target_cpu) in targets:
                target_settings = [target_setting]
                if target_os == "windows":
                    target_settings.append("@llvm//platforms/config:windows_{}_mingw_compatible".format(target_cpu))

                native.toolchain(
                    name = "%s_%s_%s_to_%s_%s" % (stage_name, exec_os, exec_cpu, target_os, target_cpu),
                    exec_compatible_with = [
                        "@platforms//cpu:" + exec_cpu,
                        "@platforms//os:" + exec_os,
                    ],
                    target_compatible_with = [
                        "@platforms//cpu:" + target_cpu,
                        "@platforms//os:" + target_os,
                    ],
                    target_settings = target_settings,
                    toolchain = _cc_toolchain_name(stage_name, exec_os, exec_cpu),
                    toolchain_type = "@bazel_tools//tools/cpp:toolchain_type",
                    visibility = ["//visibility:public"],
                )

                if target_os == "windows" and (exec_os, exec_cpu) in MSVC_TARGET_BOOTSTRAP_SUPPORTED_EXECS:
                    native.toolchain(
                        name = "%s_%s_%s_to_%s_%s_msvc" % (stage_name, exec_os, exec_cpu, target_os, target_cpu),
                        exec_compatible_with = [
                            "@platforms//cpu:" + exec_cpu,
                            "@platforms//os:" + exec_os,
                        ],
                        target_compatible_with = [
                            "@platforms//cpu:" + target_cpu,
                            "@platforms//os:" + target_os,
                        ],
                        target_settings = [
                            target_setting,
                            "@llvm//platforms/config:windows_{}_msvc".format(target_cpu),
                        ],
                        toolchain = _cc_toolchain_name(stage_name, exec_os, exec_cpu),
                        toolchain_type = "@bazel_tools//tools/cpp:toolchain_type",
                        visibility = ["//visibility:public"],
                    )
