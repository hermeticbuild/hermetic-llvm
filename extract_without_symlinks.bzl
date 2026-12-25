load("@bazel_lib//lib:repo_utils.bzl", "repo_utils")
load("@bazel_skylib//lib:paths.bzl", "paths")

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

def host_bsdtar(rctx):
    """Returns the path of the bsdtar that runs on the host."""
    platform = repo_utils.platform(rctx)
    binary = "tar.exe" if platform.startswith("windows_") else "tar"
    return rctx.path(Label("@bsd_tar_toolchains_{}//:{}".format(platform, binary)))

def _decode(mtree_path):
    """Decodes the escapes of an mtree path, such as \\040 for a space."""
    parts = mtree_path.split("\\")
    return parts[0] + "".join([_BYTES[int(part[:3], 8)] + part[3:] for part in parts[1:]])

def parse_mtree(mtree):
    """Parses the output of bsdtar with the mtree keywords type and link.

    Args:
        mtree: the output.

    Returns:
        A dict with the files as keys, and a dict of the symlinks to their targets.
    """
    files = {}
    symlinks = {}
    for line in mtree.splitlines():
        path, _, keywords = line.removeprefix("./").partition(" type=")
        if keywords == "file":
            files[_decode(path)] = None
        elif keywords.startswith("link link="):
            symlinks[_decode(path)] = _decode(keywords.removeprefix("link link="))
    return files, symlinks

def exact_pattern(path):
    """Returns the bsdtar pattern that matches only the path."""
    for special in ["\\", "*", "?", "[", "$"]:
        path = path.replace(special, "\\" + special)
    return "^" + path

def _prefixes(path):
    """Returns the directories above the path and the path."""
    parts = path.split("/")
    return ["/".join(parts[:i + 1]) for i in range(len(parts))]

def _resolve(path, symlinks):
    """Follows the symlinks in a path like the OS does.

    Returns:
        The path without symlinks, which is empty for a loop or a path outside the archive.
    """
    real = []
    pending = path.split("/")[::-1]
    followed = 0
    for _ in range(1 << 30):
        if not pending:
            break
        part = pending.pop()
        if part == "..":
            if not real:
                return ""

            # A symlink before the ".." is followed already, so this is the parent of its target.
            real.pop()
        elif part not in ["", "."]:
            target = symlinks.get("/".join(real + [part]))
            if target == None:
                real.append(part)
            elif followed == 40 or target.startswith("/"):  # Linux follows 40 symlinks.
                return ""
            else:
                followed += 1
                pending.extend(target.split("/")[::-1])
    return "/".join(real)

def files_behind_symlinks(files, symlinks):
    """Finds the files that can be reached through symlinks.

    Args:
        files: a dict with the files as keys.
        symlinks: a dict of the symlinks to their targets.

    Returns:
        A dict of each path that leads through a symlink to the file it reaches.
    """
    children = {}
    for path in files.keys() + symlinks.keys():
        for child in _prefixes(path):
            children.setdefault(paths.dirname(child), {})[child] = None

    found = {}

    # Each item is a path, the path without symlinks, and the symlinks it leads through.
    pending = [(link, link, []) for link in symlinks]
    for _ in range(1 << 30):
        if not pending:
            break
        path, real, followed = pending.pop()
        if real in symlinks:
            followed = followed + [real]
            real = _resolve(real, symlinks)

            # Ruby.framework has a symlink to the directory that holds it, which has no end.
            if not real or any([link.startswith(real + "/") for link in followed]):
                continue
        if real in files:
            found[path] = real
        for child in children.get(real, []):
            pending.append((path + child[len(real):], child, followed))
    return found

def _octal(number):
    return ("00000%o" % number)[-6:]

def _hard_links_archive(sources):
    """Returns a cpio archive of hard links, the only format with them that needs no checksums."""
    names = {}
    for path, source in sources.items():
        names.setdefault(source, [source]).append(path)

    entries = [(inode, len(group), name) for inode, group in enumerate(names.values(), 1) for name in group]
    return "".join([
        # magic, device, inode, mode, user, group, links, device, time, size of the name, size
        "070707" + _octal(0) + _octal(inode) + "100644" + _octal(0) * 2 + _octal(links) + _octal(0) +
        "0" * 11 + _octal(len(name) + 1) + "0" * 11 + name + "\000"
        for inode, links, name in entries + [(0, 1, "TRAILER!!!")]
    ])

def extract_without_symlinks(rctx, archive, args, dst):
    """Extracts an archive, with hard links to the files behind its symlinks instead of the symlinks.

    Where the filesystem has no hard links, they are copies.

    Windows only creates symlinks with a privilege, and needs to know whether the target is a
    directory, which archives don't say. Symlinks that lead to nothing in the archive are dropped.

    Args:
        rctx: the repository context.
        archive: the path of the archive, which is deleted.
        args: the bsdtar arguments that select and rename the files.
        dst: the directory to extract to.
    """
    bsdtar = host_bsdtar(rctx)

    # The names in the cpio archive of a package are UTF-8, but Windows bsdtar takes them for the
    # OEM code page. Elsewhere it keeps the bytes, and this would fail in the C locale.
    env = {"TAR_READER_OPTIONS": "cpio:hdrcharset=UTF-8"} if bsdtar.basename == "tar.exe" else {}

    def run(*arguments):
        res = rctx.execute([bsdtar] + list(arguments), environment = env)
        if res.return_code != 0:
            fail("Failed to extract archive: {}\n{}".format(res.stderr, res.stdout))

    # Decompress only once.
    run("-cf", ".downloaded.tar", *(args + ["@" + archive]))
    rctx.delete(archive)

    run("-cf", ".downloaded.mtree", "--format=mtree", "--options=!all,type,link", "@.downloaded.tar")
    files, symlinks = parse_mtree(rctx.read(".downloaded.mtree"))
    rctx.delete(".downloaded.mtree")
    if not files:
        fail("No file in the archive matches strip_prefix and includes: {}".format(" ".join(args)))

    excludes = dst + "/.downloaded.symlinks"
    rctx.file(excludes, "".join([exact_pattern(link) + "\n" for link in symlinks]), legacy_utf8 = False)
    run("-xf", ".downloaded.tar", "--no-same-owner", "-X", excludes, "-C", dst)
    rctx.delete(excludes)
    rctx.delete(".downloaded.tar")

    # -k keeps the files that the links lead to, which are empty in this archive. On Windows the
    # listing has names in the ANSI code page, and compat-2x reads them back in the same one.
    sources = files_behind_symlinks(files, symlinks)
    rctx.file(".downloaded.links", _hard_links_archive(sources), legacy_utf8 = False)
    res = rctx.execute([bsdtar, "-xkf", ".downloaded.links", "--options=cpio:compat-2x", "-C", dst])
    rctx.delete(".downloaded.links")
    if res.return_code != 0:
        # Some filesystems, such as exFAT, have no hard links.
        for path, source in sources.items():
            rctx.file(
                dst + "/" + path,
                rctx.read(dst + "/" + source),
                executable = False,
                legacy_utf8 = False,
            )
