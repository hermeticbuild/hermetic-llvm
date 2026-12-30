"""Include search paths for compiling glibc sources."""

load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")

def _glibc_source_headers_impl(ctx):
    # glibc's Makeconfig searches its source tree with -I, ahead of the
    # installed headers. cc_library includes in an external repository become
    # -isystem after the repository root, whose generic bits/ headers would
    # then shadow the sysdeps ones.
    root = ctx.label.workspace_root
    headers = depset(ctx.files.hdrs)
    return [
        DefaultInfo(files = headers),
        CcInfo(compilation_context = cc_common.create_compilation_context(
            headers = headers,
            includes = depset([
                root if include == "." else root + "/" + include
                for include in ctx.attr.includes
            ]),
        )),
    ]

glibc_source_headers = rule(
    implementation = _glibc_source_headers_impl,
    doc = "glibc source headers, searched in glibc's own include order.",
    attrs = {
        "hdrs": attr.label_list(allow_files = True),
        "includes": attr.string_list(),
    },
)
