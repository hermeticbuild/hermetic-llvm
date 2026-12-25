"""Tests for the functions of extract_without_symlinks that need no archive."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts", "unittest")
load("//:extract_without_symlinks.bzl", "exact_pattern", "extract_without_symlinks", "files_behind_symlinks", "parse_mtree")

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
        "./sdk/\\303\\251 type=file",
    ]))
    asserts.equals(env, ["sdk/a [b]/file", "sdk/\303\251"], files.keys())
    asserts.equals(env, {"sdk/l *": "a [b]", "sdk/l\\?": "a [b]/file"}, symlinks)
    asserts.equals(env, ["^sdk/l \\*", "^sdk/l\\\\\\?"], [exact_pattern(path) for path in symlinks])

    return unittest.end(env)

special_characters_test = unittest.make(_special_characters_test_impl)

def _parent_of_symlink_test_impl(ctx):
    env = unittest.begin(ctx)

    asserts.equals(
        env,
        {"include/foo.h": "other/foo.h", "include/linked/file": "other/dir/file"},
        files_behind_symlinks(
            {"foo.h": None, "other/dir/file": None, "other/foo.h": None},
            {"include/foo.h": "linked/../foo.h", "include/linked": "../other/dir"},
        ),
    )

    return unittest.end(env)

parent_of_symlink_test = unittest.make(_parent_of_symlink_test_impl)

def _symlink_loops_test_impl(ctx):
    env = unittest.begin(ctx)

    files = {"a/file": None, "b/file": None}
    asserts.equals(env, {}, files_behind_symlinks(files, {"a/self": ".", "a/root": "..", "x": "y", "y": "x"}))

    # a/b/a is a again.
    asserts.equals(
        env,
        {"a/b/file": "b/file", "b/a/file": "a/file"},
        files_behind_symlinks(files, {"a/b": "../b", "b/a": "../a"}),
    )

    return unittest.end(env)

symlink_loops_test = unittest.make(_symlink_loops_test_impl)

def _empty_archive_impl(_ctx):
    rctx = struct(
        delete = lambda path: None,
        execute = lambda command, environment = {}: struct(return_code = 0, stdout = "x86_64"),
        os = struct(arch = "amd64", name = "linux"),
        path = lambda label: struct(basename = "tar"),
        read = lambda path: "#mtree\n",
    )
    extract_without_symlinks(rctx, "archive", ["--include", "wrong/usr/**"], "sysroot")

_empty_archive = rule(_empty_archive_impl)

def _empty_archive_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "No file in the archive matches strip_prefix and includes: --include wrong/usr/**")
    return analysistest.end(env)

_empty_archive_test = analysistest.make(_empty_archive_test_impl, expect_failure = True)

def empty_archive_test(name):
    _empty_archive(
        name = name + "_subject",
        tags = ["manual"],
    )
    _empty_archive_test(
        name = name,
        target_under_test = name + "_subject",
    )
