"""Checks that ThinLTO backends get the files their command line needs, but no headers."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")

def _thin_lto_backend_inputs_test_impl(ctx):
    env = analysistest.begin(ctx)
    compiles = []
    backends = []
    for action in analysistest.target_actions(env):
        if action.mnemonic == "CppCompile":
            compiles.append(action)
        elif action.mnemonic == "CcLtoBackendCompile":
            backends.append(action)

    # Fail during analysis so the Windows build-only checks enforce this too.
    if not compiles:
        fail("Expected a source compilation")
    if not backends:
        fail("Expected a ThinLTO backend compilation")

    # Toolchain files, such as sanitizer ignorelists, that source compiles get.
    compile_inputs = {f.path: None for f in compiles[0].inputs.to_list()}
    for backend in backends:
        inputs = backend.inputs.to_list()
        input_paths = {f.path: None for f in inputs}
        if backend.argv[0] not in input_paths:
            fail("The compiler must be a backend input: %s" % backend.argv[0])
        for arg in backend.argv[1:]:
            path = arg.rpartition("=")[2]
            if path not in compile_inputs or path in input_paths:
                continue

            # A directory, such as a sysroot, needs only the files clang reads.
            if not [p for p in input_paths if p.startswith(path + "/")]:
                fail("%s is on the backend command line but not an input" % path)
        headers = [f.path for f in inputs if f.extension == "h"]
        if headers:
            fail("Backends compile bitcode and need no headers, got %d, e.g. %s" % (len(headers), headers[0]))
    return analysistest.end(env)

thin_lto_backend_inputs_test = analysistest.make(_thin_lto_backend_inputs_test_impl)

ubsan_thin_lto_backend_inputs_test = analysistest.make(
    _thin_lto_backend_inputs_test_impl,
    config_settings = {str(Label("@llvm//config:ubsan")): True},
)

cfi_thin_lto_backend_inputs_test = analysistest.make(
    _thin_lto_backend_inputs_test_impl,
    config_settings = {str(Label("@llvm//config:cfi")): True},
)

dfsan_thin_lto_backend_inputs_test = analysistest.make(
    _thin_lto_backend_inputs_test_impl,
    config_settings = {str(Label("@llvm//config:dfsan")): True},
)
