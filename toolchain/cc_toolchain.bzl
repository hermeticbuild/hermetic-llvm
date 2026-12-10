load("@rules_cc//cc/toolchains:args_list.bzl", "cc_args_list")
load("@rules_cc//cc/toolchains:feature.bzl", "cc_feature")
load("@rules_cc//cc/toolchains:feature_set.bzl", "cc_feature_set")
load("@rules_cc//cc/toolchains:toolchain.bzl", _cc_toolchain = "cc_toolchain")

_WINDOWS_MSVC_SUPPORTS_HEADER_PARSING = False

_CXX_STANDARDS = ["c++17", "c++20", "c++23", "c++26"]

def _opt_feature(name, opt_debug_level, opt_fortify_source, opt_assertions, **kwargs):
    """Returns the opt feature for these settings, declaring it unless it's the default."""
    if opt_debug_level == 0 and opt_fortify_source == 1 and not opt_assertions:
        return "@llvm//toolchain/features:opt"
    if opt_debug_level not in [0, 1, 2, 3]:
        fail("opt_debug_level must be 0, 1, 2 or 3, not {}".format(opt_debug_level))
    if opt_fortify_source not in [0, 1, 2, 3]:
        fail("opt_fortify_source must be 0, 1, 2 or 3, not {}".format(opt_fortify_source))

    # The same order as //toolchain/features:opt_compile_flags.
    if opt_debug_level == 0:
        debug_info = ["@llvm//toolchain/features:opt_no_debug_info"]
    else:
        debug_info = ["@llvm//toolchain/features:opt_debug_info_level_{}".format(opt_debug_level)]
    if opt_fortify_source == 0:
        fortify = []
    elif opt_fortify_source == 1:
        fortify = ["@llvm//toolchain/features:opt_fortify"]
    else:
        fortify = ["@llvm//toolchain/features:opt_fortify_level_{}".format(opt_fortify_source)]
    assertions = [] if opt_assertions else ["@llvm//toolchain/features:opt_disable_assertions"]
    cc_args_list(
        name = name + "_opt_compile_flags",
        args = debug_info + [
            "@llvm//toolchain/features:opt_optimization_level",
        ] + fortify + assertions + [
            "@llvm//toolchain/features:opt_function_sections",
            "@llvm//toolchain/features:opt_data_sections",
            "@llvm//toolchain/features:opt_inline_elimination",
        ],
        **kwargs
    )
    cc_feature(
        name = name + "_opt",
        args = [
            name + "_opt_compile_flags",
            "@llvm//toolchain/features:opt_link_flags",
        ],
        feature_name = "_underlying_opt",
        requires_any_of = ["@llvm//toolchain/features:opt_stub"],
        **kwargs
    )
    return name + "_opt"

def _legacy_builtin_features(name, cxx_standard, default_warnings, **kwargs):
    """Returns the generic and clang-cl legacy builtin feature sets for these settings.

    Declares them unless they're the defaults.
    """
    if cxx_standard == "c++17" and default_warnings:
        return (
            "@llvm//toolchain/features/legacy:all_legacy_builtin_features",
            "@llvm//toolchain/features/legacy:clang_cl_all_legacy_builtin_features",
        )
    if cxx_standard not in _CXX_STANDARDS:
        fail("cxx_standard must be one of {}, not {}".format(_CXX_STANDARDS, cxx_standard))

    sets = []
    for prefix, leading_args in [
        ("", []),
        ("clang_cl_", [
            "@llvm//toolchain/args:clang_cl_suppress_compiler_banner",
            "@llvm//toolchain/args:clang_cl_default_exception_handling",
            "@llvm//toolchain/args:clang_cl_default_rtti",
        ]),
    ]:
        legacy = "@llvm//toolchain/features/legacy:" + prefix + "legacy_default_"
        standard = "" if cxx_standard == "c++17" else "_" + cxx_standard.replace("+", "x")

        # The same order as //toolchain/features/legacy:<prefix>default_compile_flags.
        cc_feature(
            name = name + "_" + prefix + "default_compile_flags",
            args = leading_args + [
                legacy + "cxx_compile_flags" + standard,
                legacy + "stack_protector",
            ] + ([legacy + "warning_flags"] if default_warnings else []) + [
                legacy + "color_diagnostics",
                legacy + "frame_pointer",
            ],
            overrides = "@rules_cc//cc/toolchains/features/legacy:default_compile_flags",
            **kwargs
        )
        cc_feature_set(
            name = name + "_" + prefix + "all_legacy_builtin_features",
            all_of = [name + "_" + prefix + "default_compile_flags"],
            **kwargs
        )
        sets.append(name + "_" + prefix + "all_legacy_builtin_features")
    return (sets[0], sets[1])

def cc_toolchain(
        name,
        tool_map,
        module_map = None,
        extra_args = None,
        supports_gnu_param_file_quoting = False,
        requires_compiler_param_files = False,
        cxx_standard = "c++17",
        default_warnings = True,
        opt_debug_level = 0,
        opt_fortify_source = 1,
        opt_assertions = False,
        **kwargs):
    """Declares an LLVM cc toolchain and the targets it needs.

    The toolchain's language standard, default warnings and opt mode defaults
    can be changed for programs. The runtimes always build with the toolchain's
    own settings.

    Args:
        name: Name of the toolchain. The other targets' names start with it.
        tool_map: The cc_tool_map of the compiler and its tools.
        module_map: The module map of the compiler's builtin headers, if any.
        extra_args: Arguments to add to the toolchain's own, before its features.
        supports_gnu_param_file_quoting: Whether the execution platform's
            archiver accepts GNU-quoted response files.
        requires_compiler_param_files: Whether compile actions need response
            files.
        cxx_standard: The C++ standard to compile with, one of "c++17",
            "c++20", "c++23" and "c++26".
        default_warnings: Whether to compile with the toolchain's default
            warnings, such as -Wall. Without them, a toolchain can pass its own
            in extra_args.
        opt_debug_level: The debug info level in opt mode, from 0 (none) to 3.
        opt_fortify_source: The _FORTIFY_SOURCE level in opt mode, from 0 (not
            defined) to 3.
        opt_assertions: Whether to keep assertions in opt mode, that is, not
            define NDEBUG.
        **kwargs: Common attributes, such as `target_compatible_with`, for every
            target declared.
    """
    extra_args = extra_args or []
    opt_feature = _opt_feature(name, opt_debug_level, opt_fortify_source, opt_assertions, **kwargs)
    legacy_builtin_features, clang_cl_legacy_builtin_features = _legacy_builtin_features(
        name,
        cxx_standard,
        default_warnings,
        **kwargs
    )

    # Link and archive response files share a quoting feature. Enable the GNU
    # protocol only when the execution tool map's archiver also accepts it.
    gnu_quoting_features = [
        "@llvm//toolchain/features:gcc_quoting_for_param_files",
    ] if supports_gnu_param_file_quoting else []

    # The execution OS, not the target, bounds compile command-line length.
    # clang's GNU driver reads response files with GNU quoting on every host,
    # so this needs no quoting feature of its own. MSVC toolchains already
    # enable these features via //toolchain/features/clang_cl:enabled_features.
    compiler_param_file_features = [
        "@llvm//toolchain/features:compiler_param_file_features",
    ] if requires_compiler_param_files else []
    cc_feature_set(
        name = name + "_msvc_known_features",
        all_of = [
            opt_feature,
            "@llvm//toolchain/features:opt_stub",
            "@llvm//toolchain/features:dbg",
            "@llvm//toolchain/features:dbg_stub",
            "@llvm//toolchain/features:fastbuild",
            "@llvm//toolchain/features:fastbuild_stub",
            "@llvm//toolchain/features:archive_param_file",
            "@llvm//toolchain/features:copy_dynamic_libraries_to_binary",
            # The semantic feature is valid: clang-cl renders external include
            # directories through its /imsvc include-path replacement.
            "@llvm//toolchain/features:external_include_paths",
            "@llvm//toolchain/features:generate_pdb_file",
            "@llvm//toolchain/features:no_windows_export_all_symbols",
            "@llvm//toolchain/features:skip_virtual_includes",
            "@llvm//toolchain/features:static_link_cpp_runtimes",
            "@llvm//toolchain/features:targets_windows",
            "@llvm//toolchain/features:thin_lto_linkstatic_tests_use_shared_nonlto_backends",
            "@llvm//toolchain/features:thin_lto_all_linkstatic_use_shared_nonlto_backends",
            "@llvm//toolchain/features:windows_export_all_symbols",
            "@llvm//toolchain/features/legacy:clang_cl_experimental_replace_legacy_action_config_features",

            # LLVM CL-driver protocol: response files, layering-check
            # tolerance, CL command-line replacements, and the intentional
            # clang-cl-to-lld-link/COFF ThinLTO bridge.
            "@llvm//toolchain/features/clang_cl:known_features",
            # Target ABI: COFF link policy, CRT, validation, and explicit
            # unsupported coverage/sanitizer/header-parsing boundaries.
            "@llvm//toolchain/features/msvc:abi_known_features",
        ] + select({
            # The runtimes build with the default legacy features.
            "@llvm//toolchain:runtimes_none": ["@llvm//toolchain/features/legacy:clang_cl_all_legacy_builtin_features"],
            "@llvm//toolchain:runtimes_stage1": ["@llvm//toolchain/features/legacy:clang_cl_all_legacy_builtin_features"],
            "@llvm//toolchain:runtimes_stage1_hosted": ["@llvm//toolchain/features/legacy:clang_cl_all_legacy_builtin_features"],
            "//conditions:default": [
                clang_cl_legacy_builtin_features,
                "@llvm//toolchain/features/clang_cl:compiler_policy_features",
            ],
        }),
        **kwargs
    )

    cc_feature_set(
        name = name + "_msvc_enabled_features",
        all_of = [
            opt_feature,
            "@llvm//toolchain/features:dbg",
            "@llvm//toolchain/features:fastbuild",
            "@llvm//toolchain/features:archive_param_file",
            "@llvm//toolchain/features:static_link_cpp_runtimes",
            "@llvm//toolchain/features:targets_windows",
            clang_cl_legacy_builtin_features,

            # Protocol defaults precede target defaults. Keep the legacy
            # replacement set last so user arguments retain their ordering.
            "@llvm//toolchain/features/clang_cl:enabled_features",
            "@llvm//toolchain/features/msvc:abi_enabled_features",
            # Always last: contains user compile/link arguments.
            "@llvm//toolchain/features/legacy:clang_cl_experimental_replace_legacy_action_config_features",
        ],
        **kwargs
    )

    cc_feature_set(
        name = name + "_msvc_runtimes_enabled_features",
        all_of = [
            "@llvm//toolchain/features:archive_param_file",
            "@llvm//toolchain/features:static_link_cpp_runtimes",
            "@llvm//toolchain/features:targets_windows",
            "@llvm//toolchain/features/legacy:clang_cl_all_legacy_builtin_features",

            # Runtime construction uses the same protocol/target ordering but
            # intentionally omits ordinary opt/dbg defaults.
            "@llvm//toolchain/features/clang_cl:enabled_features",
            "@llvm//toolchain/features/msvc:abi_enabled_features",
            # Always last: contains user compile/link arguments.
            "@llvm//toolchain/features/legacy:clang_cl_experimental_replace_legacy_action_config_features",
        ],
        **kwargs
    )

    cc_feature_set(
        name = name + "_msvc_selected_enabled_features",
        all_of = select({
            "@llvm//toolchain:runtimes_none": [name + "_msvc_runtimes_enabled_features"],
            "@llvm//toolchain:runtimes_stage1": [name + "_msvc_runtimes_enabled_features"],
            "@llvm//toolchain:runtimes_stage1_hosted": [name + "_msvc_runtimes_enabled_features"],
            "//conditions:default": [name + "_msvc_enabled_features"],
        }),
        **kwargs
    )

    cc_feature_set(
        name = name + "_generic_known_features",
        all_of = [
            # TODO: Use rules_cc's layering_check once our minimum version includes https://github.com/bazelbuild/rules_cc/pull/976.
            "@llvm//toolchain/features:layering_check",
            "@rules_cc//cc/toolchains/args/layering_check:use_module_maps",
            "@llvm//toolchain/features:static_link_cpp_runtimes",
            "@llvm//toolchain/features/runtime_library_search_directories:feature",
            "@llvm//toolchain/features:parse_headers",
            "@llvm//toolchain/features/header_modules:all_header_module_features",
            "@llvm//toolchain/features:external_include_paths",
            "@llvm//toolchain/features:generate_pdb_file",
            "@llvm//toolchain/features:fdo_instrument",
            "@llvm//toolchain/features:cs_fdo_instrument",
            "@llvm//toolchain/features:fdo_optimize",
            "@llvm//toolchain/features:cs_fdo_optimize",
            "@llvm//toolchain/features:skip_virtual_includes",
            "@llvm//toolchain/features:thin_lto_linkstatic_tests_use_shared_nonlto_backends",
            "@llvm//toolchain/features:thin_lto_all_linkstatic_use_shared_nonlto_backends",
        ] + select({
            "@platforms//cpu:wasm32": ["@llvm//toolchain/features/wasm:feature"],
            "@platforms//cpu:wasm64": ["@llvm//toolchain/features/wasm:feature"],
            "//conditions:default": ["@rules_cc//cc/toolchains/args/thin_lto:feature"],
        }) + select({
            "@platforms//os:linux": [
                "@llvm//toolchain/features/interface_libraries:feature",
            ],
            "@platforms//os:macos": [
                "@llvm//toolchain/features/interface_libraries:feature",
            ],
            "//conditions:default": [],
        }) + select({
            "@llvm//toolchain:macos_complete": [
                "@llvm//toolchain/features:generate_dsym_file",
            ],
            "//conditions:default": [],
        }) + [
            # Those features are enabled internally by --compilation_mode flags family.
            # We add them to the list of known_features but not in the list of enabled_features.
            opt_feature,
            "@llvm//toolchain/features:non_legacy_builtin_features_except_opt",
            "@llvm//toolchain/features:compiler_policy_features",
            legacy_builtin_features,
            # Always last (contains user_compile_flags and user_link_flags who should apply last).
            "@llvm//toolchain/features/legacy:experimental_replace_legacy_action_config_features",
        ],
        **kwargs
    )

    cc_feature_set(
        name = name + "_generic_enabled_features",
        all_of = select({
            "@platforms//os:linux": [
                "@llvm//toolchain/features/interface_libraries:feature",
                "@llvm//toolchain/features:static_link_cpp_runtimes",
                "@llvm//toolchain/features/runtime_library_search_directories:feature",
            ],
            "@platforms//os:macos": [
                "@llvm//toolchain/features/interface_libraries:feature",
                # macOS links libc++ from the SDK, so it doesn't statically link
                # the C++ runtimes. But it does need dynamic runtime libs (e.g.
                # sanitizer dylibs) placed in runfiles with an @loader_path rpath,
                # which these two features provide. static_link_cpp_runtimes is
                # required for the toolchain to consult dynamic_runtime_lib; it is
                # a no-op for the (empty) macOS C++ runtime libs.
                "@llvm//toolchain/features:static_link_cpp_runtimes",
                "@llvm//toolchain/features/runtime_library_search_directories:feature",
            ],
            "@platforms//os:windows": [
                "@llvm//toolchain/features:static_link_cpp_runtimes",
                "@llvm//toolchain/features/runtime_library_search_directories:feature",
                "@rules_cc//cc/toolchains/args/def_file:def_file",
                "@llvm//toolchain/features:targets_windows",
            ],
            "@platforms//os:uefi": [],
            "@platforms//os:none": [],
            "@platforms//os:wasi": [],
        }) + [
            "@llvm//toolchain/features:hosted_dynamic_linker",
            "@llvm//toolchain/features:prefer_pic_for_opt_binaries",
            "@llvm//toolchain/features:sanitize_pwd",
            "@rules_cc//cc/toolchains/args/layering_check:module_maps",
            "@llvm//toolchain/features:module_map_home_cwd",
            "@llvm//toolchain/features:generate_submodules",
            "@llvm//toolchain/features:module_map_without_extern_module",
            # These are "enabled" but they only _actually_ get enabled when the underlying compilation mode is set.
            # This lets us properly order them before user_compile_flags and user_link_flags below.
            opt_feature,
            "@llvm//toolchain/features:dbg",
            "@llvm//toolchain/features:fastbuild",
            "@llvm//toolchain/features:archive_param_file",
            "@llvm//toolchain/features:parse_headers_wrapper",
            legacy_builtin_features,
            # Always last (contains user_compile_flags and user_link_flags who should apply last).
            "@llvm//toolchain/features/legacy:experimental_replace_legacy_action_config_features",
        ],
        **kwargs
    )

    cc_feature_set(
        name = name + "_generic_runtimes_only_enabled_features",
        all_of = [
            "@llvm//toolchain/features:prefer_pic_for_opt_binaries",
            "@llvm//toolchain/features:sanitize_pwd",
            "@rules_cc//cc/toolchains/args/layering_check:module_maps",
            "@llvm//toolchain/features:module_map_home_cwd",
            "@llvm//toolchain/features:generate_submodules",
            "@llvm//toolchain/features:module_map_without_extern_module",
            "@llvm//toolchain/features:archive_param_file",
            # Always last (contains user_compile_flags and user_link_flags who should apply last).
            "@llvm//toolchain/features/legacy:experimental_replace_legacy_action_config_features",
        ],
        **kwargs
    )

    cc_feature_set(
        name = name + "_generic_selected_known_features",
        all_of = compiler_param_file_features + gnu_quoting_features + select({
            "@llvm//toolchain:runtimes_none": [
                "@llvm//toolchain/features:external_include_paths",
                "@llvm//toolchain/features:fdo_optimize",
                "@llvm//toolchain/features:skip_virtual_includes",
            ],
            "@llvm//toolchain:runtimes_stage1": [
                "@llvm//toolchain/features:external_include_paths",
                "@llvm//toolchain/features:fdo_optimize",
                "@llvm//toolchain/features:skip_virtual_includes",
            ],
            "@llvm//toolchain:runtimes_stage1_hosted": [
                "@llvm//toolchain/features:external_include_paths",
                "@llvm//toolchain/features:fdo_optimize",
                "@llvm//toolchain/features:skip_virtual_includes",
            ],
            "//conditions:default": [name + "_generic_known_features"],
        }),
        **kwargs
    )

    cc_feature_set(
        name = name + "_generic_selected_enabled_features",
        all_of = compiler_param_file_features + gnu_quoting_features + select({
            "@llvm//toolchain:runtimes_none": [name + "_generic_runtimes_only_enabled_features"],
            "@llvm//toolchain:runtimes_stage1": [name + "_generic_runtimes_only_enabled_features"],
            "@llvm//toolchain:runtimes_stage1_hosted": [name + "_generic_runtimes_only_enabled_features"],
            "//conditions:default": [name + "_generic_enabled_features"],
        }),
        **kwargs
    )

    cc_feature_set(
        name = name + "_selected_known_features",
        all_of = select({
            "@platforms//os:uefi": ["@llvm//toolchain/features/legacy:uefi_legacy_replacements"],
            "@llvm//constraints/windows/abi:msvc": [name + "_msvc_known_features"],
            "//conditions:default": [name + "_generic_selected_known_features"],
        }),
        **kwargs
    )

    cc_feature_set(
        name = name + "_selected_enabled_features",
        all_of = select({
            "@platforms//os:uefi": ["@llvm//toolchain/features/legacy:uefi_legacy_replacements"],
            "@llvm//constraints/windows/abi:msvc": [name + "_msvc_selected_enabled_features"],
            "//conditions:default": [name + "_generic_selected_enabled_features"],
        }),
        **kwargs
    )

    native.alias(
        name = name + "_generic_static_runtime_lib",
        actual = select({
            "@llvm//toolchain:runtimes_none": "@llvm//runtimes:none",
            "@llvm//toolchain:runtimes_stage1": "@llvm//runtimes:none",
            "@llvm//toolchain:runtimes_stage1_hosted": "@llvm//runtimes:none",
            "//conditions:default": "@llvm//runtimes:static_runtime_lib",
        }),
        **kwargs
    )

    native.alias(
        name = name + "_static_runtime_lib",
        actual = select({
            "@platforms//os:uefi": "@llvm//runtimes:none",
            "@llvm//constraints/windows/abi:msvc": "@llvm//runtimes:none",
            "//conditions:default": name + "_generic_static_runtime_lib",
        }),
        **kwargs
    )

    native.alias(
        name = name + "_generic_dynamic_runtime_lib",
        actual = select({
            "@llvm//toolchain:runtimes_none": "@llvm//runtimes:none",
            "@llvm//toolchain:runtimes_stage1": "@llvm//runtimes:none",
            "@llvm//toolchain:runtimes_stage1_hosted": "@llvm//runtimes:none",
            "//conditions:default": "@llvm//runtimes:dynamic_runtime_lib",
        }),
        **kwargs
    )

    native.alias(
        name = name + "_dynamic_runtime_lib",
        actual = select({
            "@platforms//os:uefi": "@llvm//runtimes:none",
            "@llvm//constraints/windows/abi:msvc": "@llvm//runtimes:none",
            "//conditions:default": name + "_generic_dynamic_runtime_lib",
        }),
        **kwargs
    )

    _cc_toolchain(
        name = name,
        args = select({
            "@llvm//toolchain:runtimes_none": ["@llvm//toolchain/runtimes:toolchain_args"],
            "@llvm//toolchain:runtimes_stage1": ["@llvm//toolchain/runtimes:toolchain_args"],
            "@llvm//toolchain:runtimes_stage1_hosted": ["@llvm//toolchain/runtimes:toolchain_args"],
            "//conditions:default": ["@llvm//toolchain:toolchain_args"],
        }) + select({
            "@llvm//constraints/windows/abi:msvc": ["@llvm//toolchain/features/msvc:configuration_validation_args"],
            "@llvm//constraints/cxxstdlib:msvcstl": ["@llvm//toolchain/features/msvc:configuration_validation_args"],
            "//conditions:default": [],
        }) + extra_args,
        # clang-cl header parsing remains a named unsupported boundary. It can
        # become true only with a dialect-correct parse-only action and proved
        # module-map/layering behavior.
        supports_header_parsing = select({
            "@llvm//constraints/windows/abi:msvc": _WINDOWS_MSVC_SUPPORTS_HEADER_PARSING,
            "//conditions:default": True,
        }),
        supports_param_files = True,
        artifact_name_patterns = select({
            "@llvm//platforms/config:windows_x86_64_msvc": [
                "@llvm//toolchain:windows_msvc_object_file_pattern",
                "@llvm//toolchain:windows_msvc_static_library_pattern",
                "@llvm//toolchain:windows_msvc_alwayslink_static_library_pattern",
                "@llvm//toolchain:windows_executable_pattern",
                "@llvm//toolchain:windows_dynamic_library_pattern",
                "@llvm//toolchain:windows_interface_library_pattern",
            ],
            "@llvm//platforms/config:windows_aarch64_msvc": [
                "@llvm//toolchain:windows_msvc_object_file_pattern",
                "@llvm//toolchain:windows_msvc_static_library_pattern",
                "@llvm//toolchain:windows_msvc_alwayslink_static_library_pattern",
                "@llvm//toolchain:windows_executable_pattern",
                "@llvm//toolchain:windows_dynamic_library_pattern",
                "@llvm//toolchain:windows_interface_library_pattern",
            ],
            "@platforms//os:macos": [
                "@llvm//toolchain:macos_dynamic_library_pattern",
                "@llvm//toolchain:macos_interface_library_pattern",
            ],
            "@platforms//os:windows": [
                "@llvm//toolchain:windows_executable_pattern",
                "@llvm//toolchain:windows_mingw_dynamic_library_pattern",
            ],
            "//conditions:default": [],
        }),
        known_features = [name + "_selected_known_features"],
        enabled_features = [name + "_selected_enabled_features"],
        tool_map = tool_map,
        module_map = module_map,
        static_runtime_lib = name + "_static_runtime_lib",
        dynamic_runtime_lib = name + "_dynamic_runtime_lib",
        compiler = select({
            "@llvm//constraints/windows/abi:msvc": "clang-cl",
            "//conditions:default": "clang",
        }),
        target_libc = select({
            "@llvm//platforms/config:gnu": "glibc",
            "@llvm//platforms/config:musl": "musl",
            "@llvm//platforms/config:windows_crt_msvcrt": "msvcrt",
            "@llvm//platforms/config:windows_crt_ucrt": "ucrt",
            "@platforms//os:macos": "macosx",
            "@platforms//os:uefi": "none",
            "@platforms//os:none": "none",
            "@platforms//os:wasi": "wasi",
        }, no_match_error = "Unsupported target libc"),
        **kwargs
    )
