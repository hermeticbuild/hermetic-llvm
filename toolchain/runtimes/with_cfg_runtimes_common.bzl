load("//config:defs.bzl", "INSTRUMENTATION_SETTINGS")
load(":configuration.bzl", "RUNTIME_COMPILATION_MODE")

# Inherit only the sanitizer settings supported by the C++ standard library
# runtimes. The caller still decides whether to enable any of them.
CXX_STDLIB_INHERITED_SANITIZERS = ["asan", "msan"]

def configure_builder_for_runtimes(builder, runtime_stage, linkmode = "static", inherit_sanitizers = [], executable = False):
    # The problem is that compiler-rt and start libs can only be compiled with
    # a specific set of flags and compilation mode. It is not safe to let the user
    # interfere with them using default command line flags.
    # Explicit runtime options are supplied separately by //config:runtime_profile.
    builder.set("copt", [])
    builder.set("cxxopt", [])
    builder.set("conlyopt", [])
    builder.set("linkopt", [])
    builder.set("host_copt", [])
    builder.set("host_cxxopt", [])
    builder.set("host_conlyopt", [])
    builder.set("host_linkopt", [])

    # Runtime profiles are evaluated in their own policy's build mode, not the
    # application's -c mode. This also makes mode-dependent select() consistent.
    builder.set("compilation_mode", RUNTIME_COMPILATION_MODE)

    # Archives contain both C++ linkage variants. Build shared libraries
    # against shared musl even when applications use static libc. Archive
    # identities must not depend on application interpreter paths. Bootstrap
    # executables are different: preserve their configured linkage and loader,
    # particularly the static default used on hosts without a musl loader.
    if not executable:
        # fastbuild's default stripping must not discard delivered symbols.
        builder.set("strip", "never")
        for prefix in ["", "host_"]:
            builder.set(Label("//config:" + prefix + "musl_linkage"), "dynamic")
            builder.set(Label("//config:" + prefix + "musl_dynamic_linker"), "")

    # Release policy is expressed through compiler-personality features rather
    # than user compile options. Reset it at the same runtime boundary as the
    # options above: each runtime owns its exception, RTTI, and frame-pointer
    # requirements independently from the final LLVM product.
    builder.extend("features", [
        "-no_exceptions",
        "-no_rtti",
        "-omit_frame_pointer",
    ])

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
