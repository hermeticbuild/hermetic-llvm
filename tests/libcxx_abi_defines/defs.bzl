"""Tests of @llvm//config:libcxx_abi_defines."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts", "unittest")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@with_cfg.bzl", "with_cfg")
load("//runtimes/libcxx:shared_library.bzl", "libcxx_shared_library_name")

_ABI_DEFINES = str(Label("//config:libcxx_abi_defines"))

# The ABI options that give libc++'s hardening modes iterator and array
# bounds to check (https://libcxx.llvm.org/Hardening.html#abi).
BOUNDED_ABI_DEFINES = [
    "_LIBCPP_ABI_BOUNDED_ITERATORS",
    "_LIBCPP_ABI_BOUNDED_ITERATORS_IN_STRING",
    "_LIBCPP_ABI_BOUNDED_ITERATORS_IN_VECTOR",
    "_LIBCPP_ABI_BOUNDED_ITERATORS_IN_STD_ARRAY",
    "_LIBCPP_ABI_BOUNDED_ITERATORS_IN_OPTIONAL",
    "_LIBCPP_ABI_BOUNDED_UNIQUE_PTR",
]

bounded_cc_binary, _bounded_cc_binary_internal = with_cfg(cc_binary).set(
    Label("//config:libcxx_abi_defines"),
    BOUNDED_ABI_DEFINES,
).build()

alternate_string_cc_binary, _alternate_string_cc_binary_internal = with_cfg(cc_binary).set(
    Label("//config:libcxx_abi_defines"),
    ["_LIBCPP_ABI_ALTERNATE_STRING_LAYOUT"],
).build()

# Bazel 8 passes a list set on the command line to execution tools too, so a
# tool that needs the default ABI has to ask for it.
default_abi_cc_binary, _default_abi_cc_binary_internal = with_cfg(cc_binary).set(
    Label("//config:libcxx_abi_defines"),
    [],
).build()

def _written_content(env):
    writes = [
        action
        for action in analysistest.target_actions(env)
        if action.mnemonic == "FileWrite"
    ]
    asserts.equals(env, 1, len(writes))
    return writes[0].content if writes else None

# The subject and these tests share a target platform: config_settings changes
# only the ABI defines.
_NEWLINE_ATTRS = {
    "_windows_constraint": attr.label(default = "@platforms//os:windows"),
}

def _newline(ctx):
    # The writer ends lines as skylib's write_file does: CRLF for Windows.
    windows = ctx.attr._windows_constraint[platform_common.ConstraintValueInfo]
    return "\r\n" if ctx.target_platform_has_constraint(windows) else "\n"

def _no_abi_defines_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.equals(
        env,
        _newline(ctx).join(["// content", "// footer"]),
        _written_content(env),
    )
    return analysistest.end(env)

no_abi_defines_test = analysistest.make(
    _no_abi_defines_test_impl,
    attrs = _NEWLINE_ATTRS,
    config_settings = {_ABI_DEFINES: []},
)

def _abi_defines_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.equals(
        env,
        _newline(ctx).join([
            "// content",
            "#define _LIBCPP_ABI_BOUNDED_ITERATORS",
            "#define _LIBCPP_ABI_BOUNDED_UNIQUE_PTR",
            "// footer",
        ]),
        _written_content(env),
    )
    return analysistest.end(env)

abi_defines_test = analysistest.make(
    _abi_defines_test_impl,
    attrs = _NEWLINE_ATTRS,
    config_settings = {_ABI_DEFINES: [
        "_LIBCPP_ABI_BOUNDED_ITERATORS",
        "_LIBCPP_ABI_BOUNDED_UNIQUE_PTR",
    ]},
)

def _not_an_abi_define_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "expected a name of the form _LIBCPP_ABI_<option>")
    return analysistest.end(env)

not_an_abi_define_test = analysistest.make(
    _not_an_abi_define_test_impl,
    expect_failure = True,
    config_settings = {_ABI_DEFINES: ["_LIBCPP_HARDENING_MODE_FAST"]},
)

def _not_a_macro_name_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "expected a macro name")
    return analysistest.end(env)

not_a_macro_name_test = analysistest.make(
    _not_a_macro_name_test_impl,
    expect_failure = True,
    config_settings = {_ABI_DEFINES: ["_LIBCPP_ABI_BOUNDED_ITERATORS=1"]},
)

def _shared_library_name_test_impl(ctx):
    env = unittest.begin(ctx)
    a = "_LIBCPP_ABI_ALTERNATE_STRING_LAYOUT"
    b = "_LIBCPP_ABI_BOUNDED_ITERATORS_IN_VECTOR"
    asserts.equals(env, "libc++.so.1", libcxx_shared_library_name([]))

    # The order of the macros and repeated entries do not change the ABI.
    asserts.equals(env, libcxx_shared_library_name([a, b]), libcxx_shared_library_name([b, a, b]))

    names = {
        libcxx_shared_library_name(defines): defines
        for defines in [[], [a], [b], [a, b], BOUNDED_ABI_DEFINES]
    }
    asserts.equals(env, 5, len(names), "different macros share a name: {}".format(names))
    return unittest.end(env)

shared_library_name_test = unittest.make(_shared_library_name_test_impl)

def _distinct_libcxx_runfiles_test_impl(ctx):
    env = analysistest.begin(ctx)
    runfiles = analysistest.target_under_test(env)[DefaultInfo].default_runfiles
    libcxx_by_runfiles_path = {}
    for file in runfiles.files.to_list():
        name = file.basename
        if name.startswith("libc++") and not name.startswith("libc++abi") and ".so" in name:
            libcxx_by_runfiles_path.setdefault(file.short_path, []).append(file.path)
    asserts.true(
        env,
        len(libcxx_by_runfiles_path) >= 3,
        "expected the shared libc++ of three configurations, got {}".format(libcxx_by_runfiles_path),
    )
    for runfiles_path, paths in libcxx_by_runfiles_path.items():
        asserts.equals(
            env,
            1,
            len(paths),
            "libc++ builds share the runfiles path {}: {}".format(runfiles_path, paths),
        )
    return analysistest.end(env)

# Checks that the shared libc++ builds of three configurations, one without ABI
# defines and two with different ones, take distinct runfiles paths in the
# subject's runfiles. Where two share one, Bazel stages only one of them, and a
# program then loads the other configuration's libc++ wherever its loader
# resolves $ORIGIN inside the runfiles tree, as in remote execution.
distinct_libcxx_runfiles_test = analysistest.make(_distinct_libcxx_runfiles_test_impl)
