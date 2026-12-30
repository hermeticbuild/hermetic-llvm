"""Checks which glibc versions share one build of ASan's internal symbolizer."""

_SymbolizerArchivesInfo = provider(
    doc = "The archives merged into the internal symbolizer.",
    fields = {"paths": "Sorted list of archive paths."},
)

def _symbolizer_archives_aspect_impl(target, _ctx):
    [link] = [a for a in target.actions if a.mnemonic == "InternalizeSymbolizerBitcode"]
    return [_SymbolizerArchivesInfo(
        paths = sorted([f.path for f in link.inputs.to_list() if f.extension == "a"]),
    )]

_symbolizer_archives_aspect = aspect(implementation = _symbolizer_archives_aspect_impl)

def _platforms_transition_impl(_settings, attr):
    return {
        str(platform): {"//command_line_option:platforms": str(platform)}
        for platform in [attr.default_platform, attr.own_build] + attr.shared_build
    }

_platforms_transition = transition(
    implementation = _platforms_transition_impl,
    inputs = [],
    outputs = ["//command_line_option:platforms"],
)

def _internal_symbolizer_glibc_test_impl(ctx):
    archives = {
        platform: symbolizer[_SymbolizerArchivesInfo].paths
        for platform, symbolizer in ctx.split_attr._symbolizer.items()
    }
    default = archives[str(ctx.attr.default_platform.label)]
    if not default:
        fail("Expected the symbolizer to link archives")
    for platform in ctx.attr.shared_build:
        if archives[str(platform.label)] != default:
            fail("%s builds its own symbolizer: %s" % (platform.label, archives[str(platform.label)]))
    for path in archives[str(ctx.attr.own_build.label)]:
        if path in default:
            fail("%s shares %s with a newer glibc" % (ctx.attr.own_build.label, path))

    executable = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(executable, "#!/usr/bin/env bash\n", is_executable = True)
    return [DefaultInfo(executable = executable)]

internal_symbolizer_glibc_test = rule(
    implementation = _internal_symbolizer_glibc_test_impl,
    attrs = {
        "default_platform": attr.label(mandatory = True),
        "own_build": attr.label(mandatory = True),
        "shared_build": attr.label_list(mandatory = True),
        "_symbolizer": attr.label(
            aspects = [_symbolizer_archives_aspect],
            cfg = _platforms_transition,
            default = "@llvm-project//compiler-rt:sanitizer_common_symbolizer_internal_object",
        ),
    },
    test = True,
)
