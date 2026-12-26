"""Runtime-owned compilation settings, independent of application build mode."""

def runtime_compilation_mode(optimization):
    """Return the Bazel mode implementing the explicit runtime policy."""
    if optimization not in ["optimized", "debug"]:
        fail("Unknown runtime optimization policy: " + optimization)
    return "dbg" if optimization == "debug" else "opt"

RUNTIME_COMPILATION_MODE = select({
    Label("//config:runtimes_optimization_mode_debug"): "dbg",
    "//conditions:default": "opt",
})
