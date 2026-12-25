"""Checks module flags at analysis time: Bazel 9.3.2 crashes running the temp actions."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest")

def _save_temps_test_impl(ctx):
    env = analysistest.begin(ctx)
    seen = {}
    for action in analysistest.target_actions(env):
        for output in action.outputs.to_list():
            if output.extension not in ("ddi", "ii", "o", "s"):
                continue
            seen[output.extension] = True
            argv = action.argv
            if output.extension != "ddi" and ("c++-module" not in argv or "-Werror" not in argv):
                fail("%s: expected a module compile with -Werror, got %s" % (output.short_path, argv))
            if ("-c" in argv) != (output.extension in ("ddi", "o")):
                fail("%s: expected -c only for the scan and object, got %s" % (output.short_path, argv))
    if sorted(seen) != ["ddi", "ii", "o", "s"]:
        fail("Expected .ddi, .ii, .o and .s actions, got %s" % sorted(seen))
    return analysistest.end(env)

save_temps_test = analysistest.make(
    _save_temps_test_impl,
    config_settings = {"//command_line_option:save_temps": True},
)
