load("@bazel_lib//lib:repo_utils.bzl", "repo_utils")
load("@bazel_tools//tools/build_defs/repo:utils.bzl", "get_auth")
load(":extract_without_symlinks.bzl", "extract_without_symlinks")

_XZ_MAGIC = "\375" + "7zXZ\000"

def _unwrap_pbzx(payload):
    """Returns the xz streams of a pbzx payload, which bsdtar can't read itself."""
    if not payload.startswith("pbzx"):
        return payload

    # A 16 byte header comes before each stream. bsdtar rejects the result if
    # anything else is left between the streams or cut from one.
    streams = payload.split(_XZ_MAGIC)
    return _XZ_MAGIC.join([""] + [stream[:-16] for stream in streams[1:-1]] + [streams[-1]])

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

    host_pkgutil = Label("@toolchain-extra-prebuilts-%s//:bin/pkgutil" % (repo_utils.platform(rctx).replace("_", "-")))
    res = rctx.execute([rctx.path(host_pkgutil), "--include", payload, "--expand", ".downloaded.pkg", ".downloaded.expanded"])
    if res.return_code != 0:
        fail("Failed to extract package: {}".format(res.stderr))
    rctx.delete(".downloaded.pkg")

    rctx.file(".downloaded.payload", _unwrap_pbzx(rctx.read(".downloaded.expanded/" + payload)), legacy_utf8 = False)
    rctx.delete(".downloaded.expanded")

    # Paths in the payload start with "./", which counts as a component.
    args = ["--strip-components", str(1 + strip_prefix.count("/"))]
    for include in rctx.attr.includes:
        args.extend(["--include", strip_prefix + include])
    for exclude in rctx.attr.excludes:
        args.extend(["--exclude", strip_prefix + exclude])
    extract_without_symlinks(rctx, ".downloaded.payload", args, rctx.attr.dst)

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
