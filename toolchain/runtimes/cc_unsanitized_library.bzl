load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@rules_cc//cc/private:graph_node_info.bzl", "GraphNodeInfo")  # buildifier: disable=bzl-visibility
load("@rules_cc//cc/private/rules_impl:cc_shared_library.bzl", "graph_structure_aspect")  # buildifier: disable=bzl-visibility

def _reset_sanitizers_impl(settings, attr):
    features = settings["//command_line_option:features"]
    if attr.disable_thin_lto:
        features = [f for f in features if f not in ["thin_lto", "-thin_lto"]] + ["-thin_lto"]
    return {
        "//command_line_option:copt": settings["//command_line_option:copt"] + attr.copts,
        "//command_line_option:cxxopt": settings["//command_line_option:cxxopt"] + attr.cxxopts,
        "//command_line_option:features": features,
        "//command_line_option:platforms": str(attr.platform) if attr.platform else settings["//command_line_option:platforms"],
        "@llvm-project//third-party:llvm_enable_zstd": False if attr.disable_zstd else settings["@llvm-project//third-party:llvm_enable_zstd"],
        "@llvm-project//llvm:enable_threads": False if attr.disable_threads else settings["@llvm-project//llvm:enable_threads"],
        "//command_line_option:fission": [] if attr.disable_fission else settings["//command_line_option:fission"],
        "//config:ubsan": False,
        "//config:cfi": False,
        "//config:msan": False,
        "//config:dfsan": False,
        "//config:nsan": False,
        "//config:safestack": False,
        "//config:rtsan": False,
        "//config:tysan": False,
        "//config:tsan": False,
        "//config:asan": False,
        "//config:lsan": False,
        "//config:xray": False,
        "//config:host_ubsan": False,
        "//config:host_cfi": False,
        "//config:host_msan": False,
        "//config:host_dfsan": False,
        "//config:host_nsan": False,
        "//config:host_safestack": False,
        "//config:host_rtsan": False,
        "//config:host_tysan": False,
        "//config:host_tsan": False,
        "//config:host_asan": False,
        "//config:host_lsan": False,
        "//config:host_xray": False,

        # we are compiling sanitizers, so we want all runtimes except sanitizers.
        # TODO(cerisier): Should this be exressed with a dedicated stage ?
        "//toolchain:runtime_stage": "complete",
        "//toolchain:builtin_linker_only": True,
    }

_reset_sanitizers = transition(
    implementation = _reset_sanitizers_impl,
    inputs = [
        "//command_line_option:copt",
        "//command_line_option:cxxopt",
        "//command_line_option:features",
        "//command_line_option:fission",
        "//command_line_option:platforms",
        "@llvm-project//third-party:llvm_enable_zstd",
        "@llvm-project//llvm:enable_threads",
    ],
    outputs = [
        "//command_line_option:copt",
        "//command_line_option:cxxopt",
        "//command_line_option:features",
        "//command_line_option:fission",
        "//command_line_option:platforms",
        "@llvm-project//third-party:llvm_enable_zstd",
        "@llvm-project//llvm:enable_threads",
        "//config:ubsan",
        "//config:cfi",
        "//config:msan",
        "//config:dfsan",
        "//config:nsan",
        "//config:safestack",
        "//config:rtsan",
        "//config:tysan",
        "//config:tsan",
        "//config:asan",
        "//config:lsan",
        "//config:xray",
        "//config:host_ubsan",
        "//config:host_cfi",
        "//config:host_msan",
        "//config:host_dfsan",
        "//config:host_nsan",
        "//config:host_safestack",
        "//config:host_rtsan",
        "//config:host_tysan",
        "//config:host_tsan",
        "//config:host_asan",
        "//config:host_lsan",
        "//config:host_xray",
        "//toolchain:runtime_stage",
        "//toolchain:builtin_linker_only",
    ],
)

def _cc_unsanitized_library_impl(ctx):
    # It's a list because it's transitioned.
    dep = ctx.attr.dep[0]

    providers = [
        dep[DefaultInfo],
        dep[CcInfo],
    ]

    if GraphNodeInfo in dep:
        providers.append(dep[GraphNodeInfo])

    if OutputGroupInfo in dep:
        providers.append(dep[OutputGroupInfo])

    if InstrumentedFilesInfo in dep:
        providers.append(dep[InstrumentedFilesInfo])

    return providers

cc_unsanitized_library = rule(
    implementation = _cc_unsanitized_library_impl,
    attrs = {
        "copts": attr.string_list(),
        "cxxopts": attr.string_list(),
        "dep": attr.label(
            cfg = _reset_sanitizers,
            providers = [CcInfo],
            aspects = [graph_structure_aspect],
        ),
        "disable_thin_lto": attr.bool(
            doc = "Disable the inherited ThinLTO feature for dep and its transitive dependencies. Full LTO requires -flto in copts.",
        ),
        "disable_fission": attr.bool(
            doc = "Compile without fission. Set when copts make the objects LTO bitcode, which never produce a .dwo.",
        ),
        "disable_threads": attr.bool(
            doc = "Build dep and its transitive dependencies with LLVM_ENABLE_THREADS=0.",
        ),
        "disable_zstd": attr.bool(),
        "platform": attr.label(),
    },
)
