def _mtree_impl(ctx):
    lines = []

    for tgt, dst in ctx.attr.files.items():
        # bsdtar packs entries with the same content and nlink > 1 as hard
        # links to the first one, up to nlink entries.
        paths = [dst] + ctx.attr.hard_links.get(dst, [])
        for path in paths:
            lines.append(
                "%s uid=0 gid=0 time=1672560000 mode=0755 type=file nlink=%d content=$(location %s)" %
                (path, len(paths), str(tgt.label)),
            )

    for link_path, target in ctx.attr.symlinks.items():
        lines.append(
            "%s uid=0 gid=0 time=1672560000 mode=0755 type=link link=%s" %
            (link_path, target),
        )

    content = "\n".join(lines)
    content = ctx.expand_location(content, targets = ctx.attr.files.keys())

    if ctx.attr.format:
        content = content.format(**ctx.attr.format)

    out = ctx.actions.declare_file(ctx.attr.name)

    ctx.actions.write(
        output = out,
        content = content + "\n",
    )

    return [
        DefaultInfo(files = depset([out])),
    ]

mtree = rule(
    implementation = _mtree_impl,
    attrs = {
        "files": attr.label_keyed_string_dict(allow_files = True),
        "format": attr.string_dict(),
        "hard_links": attr.string_list_dict(
            doc = "Maps a path from `files` to the paths of its hard links.",
        ),
        "symlinks": attr.string_dict(),
    },
)
