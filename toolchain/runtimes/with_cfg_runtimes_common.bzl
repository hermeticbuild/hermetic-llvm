load("//config:defs.bzl", "INSTRUMENTATION_SETTINGS")
load(":configuration.bzl", "RUNTIME_COMPILATION_MODE")
load(":fdo.bzl", "FDO_OPTIONS")

# Inherit only the sanitizer settings supported by the C++ standard library
# runtimes. The caller still decides whether to enable any of them.
CXX_STDLIB_INHERITED_SANITIZERS = ["asan", "msan"]

def configure_builder_for_runtimes(builder, runtime_stage, linkmode = "static", inherit_sanitizers = [], executable = False, msvc = False):
    # The problem is that compiler-rt and start libs can only be compiled with
    # a specific set of flags and compilation mode. It is not safe to let the user
    # interfere with them using default command line flags.
    # Runtime optimization is controlled by runtimes_optimization_mode instead.
    builder.set("copt", [])
    builder.set("cxxopt", [])
    builder.set("conlyopt", [])
    builder.set("linkopt", [])
    builder.set("host_copt", [])
    builder.set("host_cxxopt", [])
    builder.set("host_conlyopt", [])
    builder.set("host_linkopt", [])

    # MSVC's compilation mode selects the CRT ABI (/MDd and /MTd in dbg).
    # Its runtime archives must match the application even when the separate
    # runtimes_optimization_mode selects different optimization flags.
    if not msvc:
        builder.set("compilation_mode", RUNTIME_COMPILATION_MODE)

    # Build shared libraries against shared musl even when applications use
    # static libc. Libraries do not own the deployment interpreter. Bootstrap
    # executables are different: preserve their configured linkage and loader,
    # particularly the static default used on hosts without a musl loader.
    if not executable:
        # Application stripping must not discard runtime debugging symbols.
        builder.set("strip", "never")
        for prefix in ["", "host_"]:
            builder.set(Label("//config:" + prefix + "musl_linkage"), "dynamic")
            builder.set(Label("//config:" + prefix + "musl_dynamic_linker"), "")

    for option in FDO_OPTIONS:
        builder.set(option, None)

    # Release policy is expressed through compiler-personality features rather
    # than user compile options. Reset it at the same runtime boundary as the
    # options above: each runtime owns its exception, RTTI, and frame-pointer
    # requirements independently from the final LLVM product.
    builder.extend("features", [
        "-no_exceptions",
        "-no_rtti",
        "-omit_frame_pointer",
    ])

    # Even when reached from the private symbolizer, ordinary runtimes
    # are built with exception and RTTI support.
    builder.set(Label("//runtimes:cxx_exceptions"), True)
    builder.set(Label("//runtimes:cxx_rtti"), True)

    # We are compiling runtimes without any kind of other dependencies.
    builder.set(
        Label("//toolchain:runtime_stage"),
        runtime_stage,
    )

    builder.set(
        Label("//runtimes:linkmode"),
        linkmode,
    )

    for sanitizer in inherit_sanitizers:
        if sanitizer not in INSTRUMENTATION_SETTINGS:
            fail("Unknown sanitizer to inherit: " + sanitizer)

    for setting in INSTRUMENTATION_SETTINGS:
        if setting not in inherit_sanitizers:
            builder.set(Label("//config:" + setting), False)
            builder.set(Label("//config:host_" + setting), False)

    return builder
