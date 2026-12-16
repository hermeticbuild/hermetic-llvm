"""Arguments for explicitly supplied compile and link resource directories."""

load("@rules_cc//cc/toolchains:args.bzl", "cc_args")
load("@rules_cc//cc/toolchains/impl:documented_api.bzl", "cc_args_list")

def resource_directory_args(name, compile_directory, compile_include_directory, link_directory, *, prebuilt = False):
    """Declare compiler-native compile and fully assembled link directories.

    Args:
        name: Name of the stage-gated argument group.
        compile_directory: Resource directory belonging to the selected compiler.
        compile_include_directory: The include/ child of compile_directory.
        link_directory: Label of an already assembled resource directory.
        prebuilt: Whether the compiler exposes separate resource files.
    """

    # Bootstrap compilers supply one generated tree containing both include/
    # and share/. Keep it mandatory so Clang can always read the latter.
    cc_args(
        name = name + "_compile",
        actions = ["@rules_cc//cc/toolchains/actions:source_compile_actions"],
        # Keep this semantic for driver-independent consumers such as bindgen,
        # which cannot discover the selected compiler's adjacent resources.
        args = ["-resource-dir={directory}"],
        format = {"directory": compile_directory},
        # Allowlist the directory Clang is given: the root covers non-header
        # resources recorded in dependency files, such as sanitizer
        # ignorelists under share/, and the include child holds the builtin
        # headers.
        allowlist_include_directories = [
            compile_directory,
            compile_include_directory,
        ],
        data = [compile_directory.same_package_label("builtin_resource_data") if prebuilt else compile_directory],
        scanned_hdrs = [compile_include_directory] if prebuilt else [],
    )

    cc_args(
        name = name + "_link",
        actions = ["@rules_cc//cc/toolchains/actions:link_actions"],
        # The joined form works with both Clang and clang-cl response files.
        args = ["-resource-dir={directory}"],
        data = [link_directory],
        format = {"directory": link_directory},
    )

    # Stage0 builds runtime libraries consumed by //runtimes:resource_directory
    # (including compiler-rt builtins), so it must not depend on that tree.
    # Later stages share the directory policy across ABIs, independently of
    # whether their rtlib arguments select compiler-rt; see //toolchain/runtimes:rtlib.
    #
    # rules_foreign_cc may combine CFLAGS and LDFLAGS in one driver invocation.
    # Conventional build systems put LDFLAGS last, so Clang selects the complete
    # link directory (Clang resolves repeated -resource-dir options last-wins).
    cc_args_list(
        name = name,
        args = [name + "_compile"] + select({
            "@llvm//toolchain:runtimes_none": [],
            "//conditions:default": [name + "_link"],
        }),
    )
