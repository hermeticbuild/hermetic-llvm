load("@bazel_lib//lib:repo_utils.bzl", "repo_utils")
load("@bazel_skylib//lib:paths.bzl", "paths")
load("@bazel_tools//tools/build_defs/repo:utils.bzl", "get_auth")

_XZ_MAGIC = "\375" + "7zXZ\000"

# Starlark has no function that turns a number into the byte.
_BYTES = (
    "\000\001\002\003\004\005\006\007\010\011\012\013\014\015\016\017\020\021\022\023\024\025\026\027\030\031\032\033\034\035\036\037" +
    "\040\041\042\043\044\045\046\047\050\051\052\053\054\055\056\057\060\061\062\063\064\065\066\067\070\071\072\073\074\075\076\077" +
    "\100\101\102\103\104\105\106\107\110\111\112\113\114\115\116\117\120\121\122\123\124\125\126\127\130\131\132\133\134\135\136\137" +
    "\140\141\142\143\144\145\146\147\150\151\152\153\154\155\156\157\160\161\162\163\164\165\166\167\170\171\172\173\174\175\176\177" +
    "\200\201\202\203\204\205\206\207\210\211\212\213\214\215\216\217\220\221\222\223\224\225\226\227\230\231\232\233\234\235\236\237" +
    "\240\241\242\243\244\245\246\247\250\251\252\253\254\255\256\257\260\261\262\263\264\265\266\267\270\271\272\273\274\275\276\277" +
    "\300\301\302\303\304\305\306\307\310\311\312\313\314\315\316\317\320\321\322\323\324\325\326\327\330\331\332\333\334\335\336\337" +
    "\340\341\342\343\344\345\346\347\350\351\352\353\354\355\356\357\360\361\362\363\364\365\366\367\370\371\372\373\374\375\376\377"
)

def _unwrap_pbzx(payload):
    """Returns the xz streams of a pbzx payload, which bsdtar can't read itself."""
    if not payload.startswith("pbzx"):
        return payload

    # A 16 byte header comes before each stream. bsdtar rejects the result if
    # anything else is left between the streams or cut from one.
    streams = payload.split(_XZ_MAGIC)[1:]
    return "".join([_XZ_MAGIC + stream[:-16] for stream in streams[:-1]] + [_XZ_MAGIC + streams[-1]])

def _decode(mtree_path):
    """Decodes the escapes of an mtree path, such as \\040 for a space."""
    parts = mtree_path.split("\\")
    return parts[0] + "".join([_BYTES[int(part[:3], 8)] + part[3:] for part in parts[1:]])

def parse_mtree(mtree):
    """Parses the output of bsdtar with the mtree keywords type and link.

    Args:
        mtree: the output.

    Returns:
        The files and a dict of the symlinks to their targets.
    """
    files = []
    symlinks = {}
    for line in mtree.splitlines():
        path, _, keywords = line.removeprefix("./").partition(" type=")
        if keywords == "file":
            files.append(_decode(path))
        elif keywords.startswith("link link="):
            symlinks[_decode(path)] = _decode(keywords.removeprefix("link link="))
    return files, symlinks

def exact_pattern(path):
    """Escapes a path for the bsdtar options that take patterns.

    Args:
        path: the path of a file or symlink.

    Returns:
        The pattern that matches only the path.
    """
    for special in ["\\", "*", "?", "[", "$"]:
        path = path.replace(special, "\\" + special)
    return "^" + path

def _prefixes(path):
    """Returns the path and the directories above it."""
    parts = path.split("/")
    return ["/".join(parts[:i + 1]) for i in range(len(parts))]

def _files_behind_symlinks(files, symlinks):
    """Returns a dict of each path that leads through a symlink to the file it reaches."""
    pending = {}
    for path, target in symlinks.items():
        target = paths.normalize(paths.join(paths.dirname(path), target))

        # Ruby.framework has a symlink to the directory that holds it, which has no end.
        if target not in _prefixes(path):
            pending[path] = target

    sources = {}
    files_under = {}
    found = {file: file for file in files}
    for _ in range(len(symlinks) + 1):
        sources.update(found)
        for path in found:
            for prefix in _prefixes(path):
                files_under.setdefault(prefix, []).append(path)

        # All files under a target are known once no pending symlink is above, at or below it.
        unknown = {prefix: None for path in pending for prefix in _prefixes(path)}
        ready = [
            path
            for path, target in pending.items()
            if target not in unknown and not any([prefix in pending for prefix in _prefixes(target)])
        ]
        if not ready:
            break
        found = {}
        for path in ready:
            target = pending.pop(path)
            for file in files_under.get(target, []):
                found[path + file.removeprefix(target)] = sources[file]
    if pending:
        fail("Symlink loop in package: {}".format(pending))
    return {path: source for path, source in sources.items() if path != source}

def _execute(rctx, args):
    res = rctx.execute(args)
    if res.return_code != 0:
        fail("Failed to extract package: {}".format(res.stderr))

def _http_pkg_archive_impl(rctx):
    # strip_prefix is the path of the payload in the package, then a path in the payload.
    package, payload, strip_prefix = ("/" + rctx.attr.strip_prefix + "/").partition("/Payload/")
    if not payload:
        fail("strip_prefix must contain the path of a Payload in the package: {}".format(repr(rctx.attr.strip_prefix)))
    payload = (package + "/Payload").removeprefix("/")

    rctx.download(
        url = rctx.attr.urls,
        output = ".downloaded.pkg",
        sha256 = rctx.attr.sha256,
        canonical_id = " ".join(rctx.attr.urls),
        auth = get_auth(rctx, rctx.attr.urls),
    )

    platform = repo_utils.platform(rctx)
    host_pkgutil = rctx.path(Label("@toolchain-extra-prebuilts-%s//:bin/pkgutil" % platform.replace("_", "-")))
    host_bsdtar = rctx.path(Label("@bsd_tar_toolchains_{}//:{}".format(
        platform,
        "tar.exe" if platform.startswith("windows_") else "tar",
    )))

    _execute(rctx, [host_pkgutil, "--include", payload, "--expand", ".downloaded.pkg", ".downloaded.expanded"])
    rctx.delete(".downloaded.pkg")
    rctx.file(".downloaded.payload", _unwrap_pbzx(rctx.read(".downloaded.expanded/" + payload)), legacy_utf8 = False)
    rctx.delete(".downloaded.expanded")

    # Paths in the payload start with "./", which counts as a component.
    args = ["--strip-components", str(1 + strip_prefix.count("/"))]
    for include in rctx.attr.includes:
        args.extend(["--include", strip_prefix + include])
    for exclude in rctx.attr.excludes:
        args.extend(["--exclude", strip_prefix + exclude])
    _execute(rctx, [host_bsdtar, "-cf", ".downloaded.tar"] + args + ["@.downloaded.payload"])
    rctx.delete(".downloaded.payload")

    # Windows only creates symlinks with a privilege, and needs to know whether the target is
    # a directory, which the package doesn't say. Write copies of the targets instead.
    _execute(rctx, [host_bsdtar, "-cf", ".downloaded.mtree", "--format=mtree", "--options=!all,type,link", "@.downloaded.tar"])
    files, symlinks = parse_mtree(rctx.read(".downloaded.mtree"))
    rctx.delete(".downloaded.mtree")

    symlinks_file = rctx.attr.dst + "/.downloaded.symlinks"
    rctx.file(symlinks_file, "".join([exact_pattern(path) + "\n" for path in symlinks]), legacy_utf8 = False)
    _execute(rctx, [host_bsdtar, "-xf", ".downloaded.tar", "--no-same-owner", "-X", symlinks_file, "-C", rctx.attr.dst])
    rctx.delete(symlinks_file)
    rctx.delete(".downloaded.tar")

    for path, source in _files_behind_symlinks(files, symlinks).items():
        rctx.file(
            rctx.attr.dst + "/" + path,
            rctx.read(rctx.attr.dst + "/" + source),
            executable = False,
            legacy_utf8 = False,
        )

    for file, label in rctx.attr.files.items():
        rctx.file(file, rctx.read(label))

    return rctx.repo_metadata(reproducible = True)

http_pkg_archive = repository_rule(
    _http_pkg_archive_impl,
    attrs = {
        "urls": attr.string_list(mandatory = True),
        "sha256": attr.string(mandatory = True),
        "dst": attr.string(mandatory = True),
        "includes": attr.string_list(),
        "excludes": attr.string_list(),
        "strip_prefix": attr.string(),
        "files": attr.string_keyed_label_dict(),
    },
)
