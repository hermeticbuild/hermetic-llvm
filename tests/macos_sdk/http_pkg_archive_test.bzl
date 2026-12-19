"""Tests for the names that http_pkg_archive passes between bsdtar commands."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//:http_pkg_archive.bzl", "exact_pattern", "parse_mtree")

def _special_characters_test_impl(ctx):
    env = unittest.begin(ctx)

    # From bsdtar 3.8.1.
    files, symlinks = parse_mtree("\n".join([
        "#mtree",
        "./sdk type=dir",
        "./sdk/l\\040* type=link link=a\\040[b]",
        "./sdk/l\\134? type=link link=a\\040[b]/file",
        "./sdk/a\\040[b] type=dir",
        "./sdk/a\\040[b]/file type=file",
    ]))
    asserts.equals(env, ["sdk/a [b]/file"], files)
    asserts.equals(env, {"sdk/l *": "a [b]", "sdk/l\\?": "a [b]/file"}, symlinks)
    asserts.equals(env, ["^sdk/l \\*", "^sdk/l\\\\\\?"], [exact_pattern(path) for path in symlinks])

    return unittest.end(env)

special_characters_test = unittest.make(_special_characters_test_impl)
