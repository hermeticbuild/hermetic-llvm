load(
    ":llvm_project_common.bzl",
    "LLVM_PROJECT_OVERLAY",
    "add_bolt_runtime",
    "symlink_source_and_overlay",
    "write_llvm_project_files",
)

def _materialize_overlay_directories(rctx, source_root, overlay_root):
    # Replace symlinked directories with directories of symlinks before
    # adding BUILD files. Never write into a local LLVM checkout.
    directories = ["bolt", "bolt/runtime"]
    if source_root.get_child("utils/bazel/third_party_build/pfm.BUILD").exists:
        directories.extend(["utils", "utils/bazel", "utils/bazel/third_party_build"])
    for directory in directories:
        if overlay_root.get_child(directory).exists or not source_root.get_child(directory).exists:
            continue
        rctx.delete(directory)
        target = rctx.path(directory)
        for entry in source_root.get_child(directory).readdir():
            rctx.symlink(entry, target.get_child(entry.basename))

def _llvm_project_from_path_impl(rctx):
    source_root = rctx.workspace_root.get_child(rctx.attr.path)
    overlay_root = source_root.get_child(LLVM_PROJECT_OVERLAY)
    if not overlay_root.exists:
        fail("LLVM source path {} does not contain {}".format(source_root, LLVM_PROJECT_OVERLAY))

    symlink_source_and_overlay(rctx, source_root)
    _materialize_overlay_directories(rctx, source_root, overlay_root)
    add_bolt_runtime(rctx)
    write_llvm_project_files(rctx)
    return rctx.repo_metadata(reproducible = False)

llvm_project_from_path = repository_rule(
    implementation = _llvm_project_from_path_impl,
    attrs = {
        "path": attr.string(mandatory = True),
        "targets": attr.string_list(mandatory = True),
    },
    local = True,
)
