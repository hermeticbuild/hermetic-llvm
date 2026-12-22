"""Rules for building compiler-rt's outlined AArch64 atomics."""

load("@bazel_lib//lib:copy_file.bzl", "copy_file")
load("@rules_cc//cc:cc_library.bzl", "cc_library")

def atomic_helper_cc_library(name, pat, size, model):
    unique_filename = "lse_{}_{}_{}".format(pat, size, model)

    # Keep archive member names distinct when combining individual libraries.
    copy_file(
        name = unique_filename,
        src = "lib/builtins/aarch64/lse.S",
        out = "{}.S".format(unique_filename),
        allow_symlink = True,
    )

    _atomic_library(
        name = name,
        srcs = [unique_filename],
        local_defines = ["L_%s" % pat, "SIZE=%s" % size, "MODEL=%s" % model],
    )
    return name

def _atomic_library(name, srcs, local_defines = []):
    cc_library(
        name = name,
        srcs = srcs,
        local_defines = local_defines,
        copts = select({
            # The clang-cl hermetic compilation policy already supplies both
            # options with its required /clang: spelling.
            ":windows_msvc": [],
            "//conditions:default": [
                # Normally, we would pass -nostdinc, but since we pass -nostdlibinc
                # from the runtimes toolchain args regardless, having them both causes a
                # warning about -nostdlibinc being ignored, so we duplicate the
                # -nostdlibinc and add -nobuiltininc to avoid the warning.
                #
                # -nostdinc = -nostdlibinc -nobuiltininc
                "-nostdlibinc",
                "-nobuiltininc",
            ],
        }),
        hdrs = [
            "lib/builtins/assembly.h",
        ],
        includes = ["lib/builtins"],
    )

_ASSEMBLY_HEADER = '#include "assembly.h"'

def _atomic_source(ctx, op, size, model):
    filename = "lse_{}_{}_{}.S".format(op, size, model)
    out = ctx.actions.declare_file(ctx.label.name + "/" + filename)

    # Emit the full source so DWARF line numbers refer to the generated file.
    ctx.actions.expand_template(
        template = ctx.file.src,
        output = out,
        substitutions = {
            _ASSEMBLY_HEADER: "\n".join([
                "#define L_{} 1".format(op),
                "#define SIZE {}".format(size),
                "#define MODEL {}".format(model),
                _ASSEMBLY_HEADER,
            ]),
        },
    )
    return out

def _atomic_sources_impl(ctx):
    sources = []
    for op in ["cas", "swp", "ldadd", "ldclr", "ldeor", "ldset"]:
        sizes = [1, 2, 4, 8, 16] if op == "cas" else [1, 2, 4, 8]
        for size in sizes:
            for model in range(1, 6):
                sources.append(_atomic_source(ctx, op, size, model))

    # cc_static_library visits a single library's objects in reverse order.
    # Keep the builtins archive's existing member order.
    return [DefaultInfo(files = depset(sources[::-1]))]

_atomic_sources = rule(
    implementation = _atomic_sources_impl,
    attrs = {"src": attr.label(mandatory = True, allow_single_file = True)},
)

def aarch64_atomic_helpers(name):
    """Compile all outlined atomics together while keeping separate archive members."""
    sources = name + "_sources"
    _atomic_sources(name = sources, src = "lib/builtins/aarch64/lse.S")
    _atomic_library(name = name, srcs = [":" + sources])
