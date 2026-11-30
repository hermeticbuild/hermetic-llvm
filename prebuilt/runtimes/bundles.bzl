"""Conservative initial bundles; projects may declare additional runtime_bundle targets."""

load("@llvm_version//:version.bzl", "LLVM_VERSION")
load("//constraints/cxxstdlib:cxxstdlib_versions.bzl", "CXXSTDLIBS", "LIBSTDCXXS")
load("//constraints/libc:libc_versions.bzl", "GLIBCS")
load(":defs.bzl", "runtime_bundle", "runtime_execution_bundle")

def darwin_bundles(name):
    """Package the normal target and tool-execution runtime profiles separately."""
    libraries = [
        ("clang_rt.asan.shared", "shared", "libclang_rt.asan_osx_dynamic.dylib"),
        ("clang_rt.asan_static.static", "static", "libclang_rt.asan_static_osx.a"),
        ("clang_rt.ubsan_standalone.shared", "shared", "libclang_rt.ubsan_osx_dynamic.dylib"),
        ("clang_rt.lsan.shared", "shared", "libclang_rt.lsan_osx_dynamic.dylib"),
        ("clang_rt.tsan.shared", "shared", "libclang_rt.tsan_osx_dynamic.dylib"),
        ("clang_rt.profile.static", "static", "libclang_rt.profile_osx.a"),
        ("clang_rt.fuzzer.static", "static", "libclang_rt.fuzzer_osx.a"),
        ("clang_rt.fuzzer_no_main.static", "static", "libclang_rt.fuzzer_no_main_osx.a"),
        ("clang_rt.fuzzer_interceptors.static", "static", "libclang_rt.fuzzer_interceptors_osx.a"),
        ("clang_rt.builtins.static", "static", "libclang_rt.builtins.a"),
    ]
    kwargs = dict(
        notice_files = ["@llvm-project//:runtime_notice_files"],
        srcs = ["//runtimes/compiler-rt:" + library[0] for library in libraries] + ["//runtimes/compiler-rt:sanitizers_headers_include_search_directory"],
        artifacts = [json.encode({
            "name": "compiler-rt/" + artifact,
            "kind": kind,
            "path": "lib/clang/" + LLVM_VERSION.split(".")[0] + "/lib/darwin/" + filename,
        }) for artifact, kind, filename in libraries] + [json.encode({
            "name": "compiler-rt/sanitizers_headers_include_search_directory",
            "kind": "directory",
            "path": "lib/clang/" + LLVM_VERSION.split(".")[0] + "/include",
        })],
        component = "compiler-rt",
        constraint_values = ["@platforms//os:macos"] + select({
            "@platforms//cpu:aarch64": ["@platforms//cpu:aarch64"],
            "@platforms//cpu:x86_64": ["@platforms//cpu:x86_64"],
        }),
        incompatible_features = '[["asan", "tsan"], ["lsan", "tsan"]]',
        # Only advertise combinations exercised by the publication integration
        # tests. Other built libraries can be verified in downstream catalogs.
        supported_features = ["asan", "ubsan"],
        tags = ["manual"],
        target_compatible_with = ["@platforms//os:macos"],
        target_triple = select({
            "@platforms//cpu:aarch64": "aarch64-apple-darwin",
            "@platforms//cpu:x86_64": "x86_64-apple-darwin",
        }),
    )
    runtime_bundle(name = name, **kwargs)
    runtime_execution_bundle(
        name = name + "_execution",
        target_bundle = select({"@platforms//os:macos": ":" + name, "//conditions:default": None}),
        **kwargs
    )

def _artifact(name, kind, path):
    return json.encode({"name": name, "kind": kind, "path": path})

def linux_bundles():
    """Target-configured compiler-rt and C++ library bundles, never host-selected.

    Stage each desired platform/profile/instrumentation separately. The C++
    bundle records the selected GCC version (for libstdc++) and libc ABI so
    a different platform cannot accidentally reuse its libraries or headers.
    """
    cpus = ["aarch64", "x86_64"]
    for sanitizer in ["asan", "msan"]:
        native.config_setting(
            name = "musl_" + sanitizer + "_enabled",
            constraint_values = ["//constraints/libc:musl"],
            flag_values = {"//config:" + sanitizer + "_selected_config": "true"},
        )
    constraints = ["@platforms//os:linux"] + select({
        "@platforms//cpu:" + cpu: ["@platforms//cpu:" + cpu]
        for cpu in cpus
    }) + select({
        "//constraints/libc:" + libc: ["@llvm//constraints/libc:" + libc]
        for libc in GLIBCS + ["musl"]
    })
    triples = {
        "//platforms/config:linux_{}_{}".format(cpu, abi): cpu + "-unknown-linux-" + abi
        for cpu in cpus
        for abi in ["gnu", "musl"]
    }
    common = dict(
        notice_files = ["@llvm-project//:runtime_notice_files"] + select({
            "//constraints/libc:musl": ["@musl_libc//:license_files"],
            "//conditions:default": [],
        }),
        constraint_values = constraints,
        target_triple = select(triples),
        target_compatible_with = ["@platforms//os:linux"],
        tags = ["manual"],
    )

    # Compiler-rt itself is built unsanitized. Its MSan runtime is shared by
    # both C++ library families; the instrumented C++ libraries are separate.
    libraries = [
        ("clang_rt.builtins.static", "static", "libclang_rt.builtins.a"),
        ("clang_rt.asan.static", "static", "libclang_rt.asan.a"),
        ("clang_rt.asan_cxx.static", "static", "libclang_rt.asan_cxx.a"),
        ("clang_rt.asan_static.static", "static", "libclang_rt.asan_static.a"),
        ("clang_rt.asan.shared", "shared", "libclang_rt.asan.so"),
        ("clang_rt.msan.static", "static", "libclang_rt.msan.a"),
        ("clang_rt.msan_cxx.static", "static", "libclang_rt.msan_cxx.a"),
        ("clang_rt.ubsan_standalone.static", "static", "libclang_rt.ubsan_standalone.a"),
        ("clang_rt.ubsan_standalone_cxx.static", "static", "libclang_rt.ubsan_standalone_cxx.a"),
        ("clang_rt.ubsan_loop_detect.static", "static", "libclang_rt.ubsan_loop_detect.a"),
        ("clang_rt.crtbegin", "static", "clang_rt.crtbegin.a"),
        ("clang_rt.crtend", "static", "clang_rt.crtend.a"),
        ("clang_rt.crtbegin.object", "file", "clang_rt.crtbegin.o"),
        ("clang_rt.crtend.object", "file", "clang_rt.crtend.o"),
    ]
    musl_libraries = [
        library
        for library in libraries
        if any([library[0].startswith(prefix) for prefix in ["clang_rt.builtins.", "clang_rt.msan.", "clang_rt.msan_cxx.", "clang_rt.crt"]])
    ]
    compiler = dict(
        common,
        component = "compiler-rt",
        supported_features = select({
            "//constraints/libc:musl": ["msan"],
            "//conditions:default": ["asan", "msan", "ubsan"],
        }),
        incompatible_features = '[["asan", "msan"]]',
        srcs = select({
            "//constraints/libc:musl": ["//runtimes/compiler-rt:" + name for name, _kind, _file in musl_libraries],
            "//conditions:default": ["//runtimes/compiler-rt:" + name for name, _kind, _file in libraries],
        }) + [
            "//runtimes/compiler-rt:sanitizers_headers_include_search_directory",
            "//runtimes:crti_object",
            "//runtimes:crtn_object",
        ],
        artifacts = select({
            condition: [
                _artifact("compiler-rt/" + name, kind, "lib/clang/" + LLVM_VERSION.split(".")[0] + "/lib/" + triple + "/" + filename)
                for name, kind, filename in (musl_libraries if triple.endswith("-musl") else libraries)
            ]
            for condition, triple in triples.items()
        }) + [
            _artifact("compiler-rt/sanitizers_headers_include_search_directory", "directory", "lib/clang/" + LLVM_VERSION.split(".")[0] + "/include"),
            _artifact("crt/crti_object", "file", "lib/crti.o"),
            _artifact("crt/crtn_object", "file", "lib/crtn.o"),
        ],
    )
    runtime_bundle(name = "compiler_rt_linux", **compiler)
    runtime_execution_bundle(
        name = "compiler_rt_linux_execution",
        target_bundle = select({"@platforms//os:linux": ":compiler_rt_linux", "//conditions:default": None}),
        **compiler
    )

    libcxx = [
        ("libcxx/libcxx.static", "static", "lib/libc++.a"),
        ("libcxx/libcxx.shared", "shared", "lib/libc++.so.1"),
        ("libcxx/libcxxabi.static", "static", "lib/libc++abi.a"),
        ("libcxx/libcxxabi.shared", "shared", "lib/libc++abi.so.1"),
        ("libcxx/libcxx_headers_include_search_directory", "directory", "include/c++/v1"),
        ("libcxx/libcxxabi_headers_include_search_directory", "directory", "include/c++abi"),
        ("libcxx/libcxx_public_headers_directory", "directory", "headers/public"),
        ("libcxx/libcxx_detail_headers_directory", "directory", "headers/detail"),
    ]
    libstdcxx = [
        ("libstdcxx/libstdcxx.static", "static", "lib/libstdc++.a"),
        ("libstdcxx/libstdcxx.shared", "shared", "lib/libstdc++.so.6"),
        ("libstdcxx/libsupcxx.static", "static", "lib/libsupc++.a"),
        ("libstdcxx/libstdcxxfs.static", "static", "lib/libstdc++fs.a"),
        ("libstdcxx/headers_include_search_directory", "directory", "include/c++"),
        ("libstdcxx/abi_headers_include_search_directory", "directory", "include/abi"),
    ]
    unwind = [
        ("libunwind/libunwind.static", "static", "lib/libunwind.a"),
        ("libunwind/libunwind.shared", "shared", "lib/libunwind.so.1"),
    ]
    selected = {
        "//constraints/cxxstdlib:" + value: (libstdcxx if value in LIBSTDCXXS else libcxx) + unwind
        for value in CXXSTDLIBS
        if value != "msvcstl"
    }
    cxx = dict(
        common,
        notice_files = common["notice_files"] + select({
            "//constraints/cxxstdlib:" + value: ["@gcc//:license_files"] if value.startswith("libstdcxx.") else []
            for value in CXXSTDLIBS
            if value != "msvcstl"
        }),
        component = "cxxstdlib",
        constraint_values = constraints + select({
            "//constraints/cxxstdlib:" + value: ["@llvm//constraints/cxxstdlib:" + value]
            for value in CXXSTDLIBS
            if value != "msvcstl"
        }),
        variant = select({
            "//config:asan_enabled": "asan",
            "//config:msan_enabled": "msan",
            "//conditions:default": "default",
        }),
        required_features = select({
            "//config:asan_enabled": ["asan"],
            "//config:msan_enabled": ["msan"],
            "//conditions:default": [],
        }),
        supported_features = select({
            ":musl_msan_enabled": ["msan"],
            ":musl_asan_enabled": [],
            "//constraints/libc:musl": [],
            "//config:asan_enabled": ["asan", "ubsan"],
            "//config:msan_enabled": ["msan", "ubsan"],
            "//conditions:default": ["ubsan"],
        }),
        srcs = select({key: ["//runtimes/" + name.replace("/", ":", 1) for name, _kind, _path in artifacts] for key, artifacts in selected.items()}),
        artifacts = select({key: [_artifact(*artifact) for artifact in artifacts] for key, artifacts in selected.items()}),
    )
    runtime_bundle(name = "cxxstdlib_linux", **cxx)
    runtime_execution_bundle(
        name = "cxxstdlib_linux_execution",
        target_bundle = select({"@platforms//os:linux": ":cxxstdlib_linux", "//conditions:default": None}),
        **cxx
    )

    # musl's shared libc is also its ELF interpreter. Package it together with
    # the public headers and every startup-object variant; deployment chooses
    # its absolute interpreter path independently from archive compatibility.
    musl_artifacts = [
        ("musl/musl_libc.static", "static", "lib/libc.a"),
        ("musl/musl_libc.shared", "shared", "lib/libc.so"),
        ("musl/musl_headers_include_search_directory", "directory", "include"),
    ] + [
        ("musl/musl_" + name + ".object", "file", "lib/" + filename)
        for name, filename in [("crt1", "crt1.o"), ("Scrt1", "Scrt1.o"), ("rcrt1", "rcrt1.o")]
    ]
    musl = dict(
        common,
        component = "libc",
        target_compatible_with = ["@platforms//os:linux", "//constraints/libc:musl"],
        supported_features = ["msan"],
        srcs = ["//runtimes/" + name.replace("/", ":", 1) for name, _kind, _path in musl_artifacts],
        artifacts = [_artifact(*artifact) for artifact in musl_artifacts],
    )
    runtime_bundle(name = "musl_linux", **musl)
    runtime_execution_bundle(
        name = "musl_linux_execution",
        target_bundle = select({"@platforms//os:linux": ":musl_linux", "//conditions:default": None}),
        **musl
    )
