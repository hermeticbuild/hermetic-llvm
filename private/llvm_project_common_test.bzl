"""Generated runtime notices must not write into local source-tree entries."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load(":llvm_project_common.bzl", "write_llvm_project_files")

_DIRECTORY = "_hermetic_runtime_notices"

def _context(existing = [], dangling = [], licenses = True):
    outputs = {}
    contents = {
        "llvm/CMakeLists.txt": "set(LLVM_VERSION_MAJOR 23)\nset(LLVM_VERSION_MINOR 1)\nset(LLVM_VERSION_PATCH 6)\n",
        "cmake/Modules/LLVMVersion.cmake": "",
    }
    if licenses:
        contents.update({"LICENSE.TXT": "root notice", "compiler-rt/LICENSE.TXT": "compiler-rt notice"})
    return struct(
        attr = struct(targets = []),
        path = lambda name: struct(
            path = name,
            exists = name in contents or (name in existing and name not in dangling),
            readdir = lambda: [struct(basename = entry) for entry in existing],
        ),
        read = lambda source: contents[source if type(source) == "string" else source.path],
        file = lambda path, content, executable: outputs.update({path: struct(content = content, executable = executable)}),
    ), outputs

def _verify(ctx, existing, dangling, directory):
    env = unittest.begin(ctx)
    rctx, outputs = _context(existing = existing, dangling = dangling)
    write_llvm_project_files(rctx)
    for name, text in [("llvm-project", "root notice"), ("compiler-rt", "compiler-rt notice")]:
        path = directory + "/" + name + ".LICENSE.TXT"
        asserts.true(env, path in outputs, "Generated notice missing: " + path)
        if path in outputs:
            asserts.equals(env, text, outputs[path].content)
            asserts.false(env, outputs[path].executable)
        asserts.true(env, path in outputs["BUILD.bazel"].content)
    for entry in existing:
        asserts.false(env, any([path.startswith(entry + "/") for path in outputs]), "Wrote through source entry: " + entry)
    return unittest.end(env)

_fresh_test = unittest.make(lambda ctx: _verify(ctx, [], [], _DIRECTORY))
_directory_test = unittest.make(lambda ctx: _verify(ctx, [_DIRECTORY], [], _DIRECTORY + "_1"))
_dangling_test = unittest.make(lambda ctx: _verify(ctx, [_DIRECTORY, _DIRECTORY + "_1"], [_DIRECTORY + "_1"], _DIRECTORY + "_2"))

def _minimal_impl(ctx):
    env = unittest.begin(ctx)
    rctx, outputs = _context(licenses = False)
    write_llvm_project_files(rctx)
    asserts.false(env, any([path.startswith(_DIRECTORY) for path in outputs]))
    asserts.true(env, "srcs = []," in outputs["BUILD.bazel"].content)
    return unittest.end(env)

_minimal_test = unittest.make(_minimal_impl)

def llvm_project_common_test_suite(name):
    """Test self-contained notices, source-directory safety and minimal fixtures."""
    unittest.suite(name, _fresh_test, _directory_test, _dangling_test, _minimal_test)
