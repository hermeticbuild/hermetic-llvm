"""Runtime catalog schema, exact source identity and variant regressions."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load(":catalog.bzl", "RUNTIME_BUILD_REVISION", "catalog_errors", "compatible_archives", "feature_errors", "features_match", "profile_errors", "profiles_match", "runtime_features", "split_debug_requested")

_ENTRY = {
    "id": "llvm-23.1.6-linux-x86_64",
    "llvm_version": "23.1.6",
    "llvm_source_sha256": "a" * 64,
    "build_revision": RUNTIME_BUILD_REVISION,
    "target_triple": "x86_64-unknown-linux-gnu",
    "component": "compiler-rt",
    "variant": "default",
    "url": "https://example.test/runtime.tar.zst",
    "sha256": "b" * 64,
    "constraint_values": ["@platforms//os:linux", "@platforms//cpu:x86_64", "@llvm//constraints/libc:gnu.2.28"],
    "flag_values": {"@llvm//config:runtimes_optimization_mode": "optimized"},
    "build_profile": {
        "options": {"copts": [], "cxxopts": [], "conlyopts": [], "linkopts": []},
        "optimization": "optimized",
        "compilation_mode": "fastbuild",
        "features": [],
        "disabled_features": [],
        "macos_minimum_os": "14.0",
        "native_options": {},
    },
    "features": {"supported": ["asan", "ubsan", "lsan", "tsan"], "incompatible": [["asan", "tsan"]]},
    "artifacts": {"compiler-rt/clang_rt.asan.static": {"kind": "static", "path": "lib/clang/23/lib/x86_64-unknown-linux-gnu/libclang_rt.asan.a"}},
}

def _catalog(*entries):
    return {"schema_version": 1, "archives": list(entries)}

def _schema_test_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, [], catalog_errors(_catalog()))
    asserts.equals(env, [], catalog_errors(_catalog(_ENTRY)))
    for key, value, message in [
        ("sha256", "bad", "hexadecimal SHA-256"),
        ("llvm_source_sha256", "bad", "hexadecimal SHA-256"),
        ("constraint_values", ["@platforms//os:linux"], "explicit target OS and CPU"),
        ("flag_values", [], "setting labels to strings"),
        ("artifacts", {}, "artifacts map"),
        ("artifacts", {"x": {"kind": "file", "path": "../outside"}}, "invalid artifact"),
        ("artifacts", {"x": {"kind": "file", "path": "/outside"}}, "invalid artifact"),
        ("artifacts", {"x": {"kind": "file", "path": "lib/../outside"}}, "invalid artifact"),
        ("artifacts", {"x": {"kind": "file", "path": "C:/outside"}}, "invalid artifact"),
        ("artifacts", {"x": {"kind": "file", "path": "C:outside"}}, "invalid artifact"),
        ("artifacts", {"x": {"kind": "file", "path": "lib/runtime.a:stream"}}, "invalid artifact"),
        ("artifacts", {"probe:static": {"kind": "static", "path": "lib/probe.a"}}, "invalid artifact"),
        ("artifacts", {"x": {"kind": "unknown", "path": "lib/x"}}, "invalid artifact"),
        ("artifacts", {"x": {"kind": "static", "path": "lib/x.a", "debug_symbols": "lib/x.a.dSYM"}}, "adjacent Darwin"),
        ("artifacts", {"x": {"kind": "shared", "path": "lib/x.so", "debug_symbols": "lib/x.so.dSYM"}}, "adjacent Darwin"),
    ]:
        asserts.true(env, any([message in error for error in catalog_errors(_catalog(dict(_ENTRY, **{key: value})))]), key)
    asserts.true(env, bool(catalog_errors({"schema_version": 2, "archives": []})))
    asserts.true(env, any(["duplicate runtime archive id" in error for error in catalog_errors(_catalog(_ENTRY, _ENTRY))]))
    asserts.true(env, any(["ambiguous runtime artifact" in error for error in catalog_errors(_catalog(_ENTRY, dict(_ENTRY, id = "another")))]))
    producer = dict(_ENTRY, id = "another-producer", build_provenance = {"bazel_version": "another"})
    asserts.true(env, any(["ambiguous runtime artifact" in error for error in catalog_errors(_catalog(_ENTRY, producer))]))
    asserts.true(env, any(["build_provenance must be an object" in error for error in catalog_errors(_catalog(dict(_ENTRY, build_provenance = [])))]))
    asserts.equals(env, [], catalog_errors(_catalog(dict(_ENTRY, notices = ["licenses/LLVM.LICENSE.TXT"]))))
    for notices in [None, "LICENSE", ["../LICENSE"], ["/LICENSE"], ["C:/LICENSE"], ["licenses/LLVM:stream"], [False], ["licenses/LLVM", "licenses/LLVM"]]:
        errors = catalog_errors(_catalog(dict(_ENTRY, notices = notices)))
        asserts.true(env, any(["notice" in error for error in errors]), str(notices))
    overlapping = dict(_ENTRY, id = "overlapping", features = {"supported": ["asan"]})
    asserts.true(env, any(["ambiguous runtime artifact" in error for error in catalog_errors(_catalog(_ENTRY, overlapping))]))
    darwin = dict(_ENTRY, constraint_values = ["@platforms//os:macos", "@platforms//cpu:aarch64"], artifacts = {"probe/shared": {"kind": "shared", "path": "lib/probe.dylib", "debug_symbols": "lib/probe.dylib.dSYM"}})
    asserts.equals(env, [], catalog_errors(_catalog(darwin)))
    for symbols in ["../outside.dSYM", "/outside.dSYM", "lib/other.dylib.dSYM", [], None]:
        invalid = dict(darwin, artifacts = {"probe/shared": dict(darwin["artifacts"]["probe/shared"], debug_symbols = symbols)})
        asserts.true(env, any(["adjacent Darwin" in error for error in catalog_errors(_catalog(invalid))]), str(symbols))
    return unittest.end(env)

def _matching_test_impl(ctx):
    env = unittest.begin(ctx)
    old = dict(_ENTRY, id = "old", llvm_version = "23.1.2")
    index = _catalog(old, _ENTRY)
    asserts.equals(env, [_ENTRY], compatible_archives(index, "23.1.6", "a" * 64))
    asserts.equals(env, [old], compatible_archives(index, "23.1.2", "a" * 64))

    # Source-patch/build-policy changes invalidate the previous recipe even
    # when the upstream LLVM archive hash and release version are unchanged.
    previous_recipe = dict(_ENTRY, build_revision = str(int(RUNTIME_BUILD_REVISION) - 1))
    asserts.equals(env, [], compatible_archives(_catalog(previous_recipe), "23.1.6", "a" * 64))
    for version, source, revision in [
        ("23.1.5", "a" * 64, RUNTIME_BUILD_REVISION),
        ("23.1.6", "c" * 64, RUNTIME_BUILD_REVISION),
        ("23.1.6", "", RUNTIME_BUILD_REVISION),
        ("23.1.6", "a" * 64, str(int(RUNTIME_BUILD_REVISION) + 1)),
    ]:
        asserts.equals(env, [], compatible_archives(index, version, source, revision))
    for mode in ["opt", "dbg", "fastbuild"]:
        for enabled in [[], ["dbg"], ["opt", "dbg"], ["fastbuild", "opt", "dbg"]]:
            profile = dict(_ENTRY["build_profile"], compilation_mode = mode, native_options = {"fission": enabled})
            active = mode in enabled
            asserts.equals(env, active, split_debug_requested(profile))
            asserts.equals(env, not active, profiles_match(profile, profile))
            asserts.equals(env, active, any(["DWO/DWP delivery" in error for error in profile_errors(profile)]))
    for option in ["copts", "cxxopts", "conlyopts"]:
        for value in [
            "-gsplit-dwarf",
            "-gsplit-dwarf=split",
            "-gsplit-dwarf=single",
            "-split-dwarf-file",
            "-split-dwarf-file=runtime.dwo",
            "-split-dwarf-output",
            "-split-dwarf-output=runtime.dwo",
            "-Xclang=-split-dwarf-file",
            "-Xclang=-split-dwarf-file=runtime.dwo",
            "-Xclang=-split-dwarf-output",
            "-Xclang=-split-dwarf-output=runtime.dwo",
            "-Wp,-split-dwarf-file,runtime.dwo",
            "-Wp,-split-dwarf-output=runtime.dwo",
            "-Wp,-split-dwarf-file,runtime.dwo,-split-dwarf-output,runtime.dwo",
        ]:
            profile = dict(_ENTRY["build_profile"], options = dict(_ENTRY["build_profile"]["options"], **{option: [value]}))
            asserts.true(env, split_debug_requested(profile))
            asserts.false(env, profiles_match(profile, profile))
            asserts.true(env, bool(profile_errors(profile)))
    profile = dict(_ENTRY["build_profile"], options = dict(_ENTRY["build_profile"]["options"], copts = ["-g", "-gno-split-dwarf", "-DOPTION=-split-dwarf-output", "-Wp,-DOPTION=-split-dwarf-output", "-fdebug-prefix-map=original=-split-dwarf-file"]))
    asserts.false(env, split_debug_requested(profile))
    asserts.true(env, profiles_match(profile, profile))
    for invalid in [None, True, "dbg", ["invalid"], [False]]:
        profile = dict(_ENTRY["build_profile"], native_options = {"fission": invalid})
        asserts.true(env, any(["must list compilation modes" in error for error in profile_errors(profile)]), str(invalid))
    return unittest.end(env)

def _variants_test_impl(ctx):
    env = unittest.begin(ctx)
    for component in ["libcxx", "libstdcxx"]:
        for version in ["23.1.2", "23.1.6"]:
            entries = []
            for variant in ["default", "asan", "msan"]:
                flags = {
                    "@llvm//config:asan_selected_config": "true" if variant == "asan" else "false",
                    "@llvm//config:msan_selected_config": "true" if variant == "msan" else "false",
                }
                entries.append(dict(_ENTRY, id = component + "-" + version + "-" + variant, llvm_version = version, component = component, variant = variant, flag_values = flags))
            asserts.equals(env, [], catalog_errors(_catalog(*entries)))
    arm = dict(_ENTRY, id = "arm", constraint_values = ["@platforms//os:linux", "@platforms//cpu:aarch64"])
    asserts.equals(env, [], catalog_errors(_catalog(_ENTRY, arm)))
    for library, constraint in [("libcxx", "libcxx"), ("libstdcxx", "libstdcxx.17.0.0")]:
        artifact = {library + "/library.static": {"kind": "static", "path": "lib/library.a"}}
        missing = dict(_ENTRY, artifacts = artifact)
        asserts.true(env, bool(catalog_errors(_catalog(missing))))
        correct = dict(missing, constraint_values = _ENTRY["constraint_values"] + ["@llvm//constraints/cxxstdlib:" + constraint])
        asserts.equals(env, [], catalog_errors(_catalog(correct)))
        if library == "libstdcxx":
            asserts.true(env, bool(catalog_errors(_catalog(dict(correct, constraint_values = [c for c in correct["constraint_values"] if "/libc:" not in c])))))
    musl = dict(_ENTRY, artifacts = {"musl/musl_libc.shared": {"kind": "shared", "path": "lib/libc.so"}})
    asserts.true(env, any(["musl artifacts require" in error for error in catalog_errors(_catalog(musl))]))
    musl = dict(musl, constraint_values = ["@platforms//os:linux", "@platforms//cpu:x86_64", "@llvm//constraints/libc:musl"])
    asserts.equals(env, [], catalog_errors(_catalog(musl)))
    return unittest.end(env)

def _features_test_impl(ctx):
    env = unittest.begin(ctx)
    features = _ENTRY["features"]
    for active in [[], ["asan"], ["tsan"], ["ubsan"], ["asan", "ubsan"], ["lsan", "ubsan"]]:
        asserts.true(env, features_match(features, active), str(active))
    for active in [["msan"], ["asan", "tsan"], ["asan", "ubsan", "tsan"]]:
        asserts.false(env, features_match(features, active), str(active))
    msan = {"supported": ["msan", "ubsan"], "required": ["msan"], "unsupported": ["asan", "tsan"]}
    asserts.true(env, features_match(msan, ["msan"]))
    asserts.true(env, features_match(msan, ["msan", "ubsan"]))
    asserts.false(env, features_match(msan, []))
    asserts.false(env, features_match(msan, ["ubsan"]))
    for invalid in [{}, {"supported": ["typo"]}, {"supported": [], "required": ["msan"]}, {"supported": ["asan"], "unsupported": ["asan"]}, {"supported": ["asan"], "incompatible": [["asan"]]}]:
        asserts.true(env, bool(feature_errors(invalid)))
    return unittest.end(env)

def _profile_test_impl(ctx):
    env = unittest.begin(ctx)
    generic = _ENTRY["build_profile"]
    asserts.equals(env, [], runtime_features(["no_exceptions", "no_rtti", "omit_frame_pointer"]))
    asserts.equals(env, ["thin_lto"], runtime_features(["thin_lto", "no_rtti"]))
    asserts.equals(env, [], profile_errors(generic))
    asserts.true(env, profiles_match(generic, dict(generic)))
    for field, value in [("optimization", "debug"), ("compilation_mode", "opt"), ("features", ["thin_lto"]), ("disabled_features", ["pic"]), ("native_options", {"force_pic": True}), ("macos_minimum_os", "15.0"), ("settings", {"empty_sysroot": False})]:
        asserts.false(env, profiles_match(generic, dict(generic, **{field: value})), field)
    for flags in [["-march=x86-64-v3"], ["-mtune=generic"], ["-O3"], ["-g"], ["-fno-exceptions"], ["-flto=thin"]]:
        tuned = dict(generic, options = dict(generic["options"], copts = flags))
        asserts.false(env, profiles_match(generic, tuned), str(flags))
        asserts.true(env, profiles_match(tuned, dict(tuned)))
    first = dict(generic, options = dict(generic["options"], copts = ["-O1", "-O3"]))
    second = dict(generic, options = dict(generic["options"], copts = ["-O3", "-O1"]))
    asserts.false(env, profiles_match(first, second))
    opaque = dict(generic, native_options = {"unfingerprinted": ["fdo_optimize"]})
    asserts.false(env, profiles_match(opaque, opaque))
    asserts.true(env, bool(profile_errors({})))
    for mode in ["fastbuild", "opt", "dbg"]:
        for optimization in ["optimized", "debug"]:
            profile = dict(generic, compilation_mode = mode, optimization = optimization)
            asserts.equals(env, [], profile_errors(profile))
            asserts.true(env, profiles_match(profile, dict(profile)))
            for channel in ["copts", "cxxopts", "conlyopts", "linkopts"]:
                changed = dict(profile, options = dict(profile["options"], **{channel: ["-g"]}))
                asserts.false(env, profiles_match(profile, changed), channel)
    for field in ["optimization", "compilation_mode"]:
        asserts.true(env, bool(profile_errors(dict(generic, **{field: "typo"}))))
    asserts.equals(env, [], catalog_errors(_catalog(_ENTRY, dict(_ENTRY, id = "tuned", build_profile = first))))
    return unittest.end(env)

_schema_test = unittest.make(_schema_test_impl)
_matching_test = unittest.make(_matching_test_impl)
_variants_test = unittest.make(_variants_test_impl)
_features_test = unittest.make(_features_test_impl)
_profile_test = unittest.make(_profile_test_impl)

def catalog_test_suite(name):
    unittest.suite(name, _schema_test, _matching_test, _variants_test, _features_test, _profile_test)
