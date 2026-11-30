"""Build/install runtime components in a compiler-independent archive layout."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@bazel_skylib//rules/directory:providers.bzl", "DirectoryInfo")
load("@gcc//:source.bzl", "GCC_RELEASE_SOURCES")
load("@llvm_version//:version.bzl", "LLVM_SOURCE_SHA256", "LLVM_VERSION")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@runtime_producer_bazel_version//:version.bzl", "BAZEL_VERSION")
load("//runtimes/prebuilt:catalog.bzl", "RUNTIME_BUILD_REVISION", "RUNTIME_FEATURES", "catalog_errors", "split_debug_requested")
load("//runtimes/prebuilt:profile.bzl", "PROFILE_ATTRS", "build_profile")
load("//toolchain/runtimes:configuration.bzl", "runtime_build_configuration")

_PYTHON_BUILD_TOOLCHAIN = "@rules_python//python:exec_tools_toolchain_type"
_PYTHON_EXEC_GROUP = "runtime_python"

RuntimeBundleInfo = provider(
    "Runtime recipe metadata used to share equivalent native role archives.",
    fields = {"metadata": "Complete runtime recipe, profile and provenance before packaging."},
)

_RuntimeDebugInputsInfo = provider(
    "Objects and archives required to resolve a producer's debug map.",
    fields = {"files": "Depset of declared link objects and archives."},
)

def _runtime_debug_inputs_impl(target, ctx):
    """Retain the link objects before a producer's Mach-O debug map expires."""
    files = []
    transitive = []
    if DefaultInfo in target:
        files.extend([file for file in target[DefaultInfo].files.to_list() if file.extension in ["o", "obj", "a", "lib"]])
    if OutputGroupInfo in target and hasattr(target[OutputGroupInfo], "compilation_outputs"):
        # cc_library's normal files are archives, but its debug map references
        # the individual link objects. Declare those independently as well.
        files.extend([file for file in target[OutputGroupInfo].compilation_outputs.to_list() if file.extension in ["o", "obj"]])
    if CcInfo in target:
        for linker_input in target[CcInfo].linking_context.linker_inputs.to_list():
            for library in linker_input.libraries:
                files.extend([file for file in [library.static_library, library.pic_static_library] if file])
                files.extend(library.objects or [])
                files.extend(library.pic_objects or [])
    if ctx.rule:
        # exports includes with_cfg's transitioning aliases. Do not traverse
        # toolchain attributes: they are not this library's link objects.
        for name in ["deps", "implementation_deps", "exports", "srcs"]:
            dependencies = getattr(ctx.rule.attr, name, [])
            if type(dependencies) != "list":
                dependencies = [dependencies]
            transitive.extend([dep[_RuntimeDebugInputsInfo].files for dep in dependencies if type(dep) == "Target" and _RuntimeDebugInputsInfo in dep])
    return [_RuntimeDebugInputsInfo(files = depset(files, transitive = transitive))]

_runtime_debug_inputs = aspect(
    implementation = _runtime_debug_inputs_impl,
    attr_aspects = ["deps", "implementation_deps", "exports", "srcs"],
)

def _runtime_bundle_impl(ctx):
    if not LLVM_SOURCE_SHA256:
        fail("Publish runtimes from indexed release sources, not a custom LLVM source override")
    if ctx.attr._allow_downloads[BuildSettingInfo].value:
        fail("Runtime publication requires --@llvm//config:runtime_allow_download=false; never repackage a downloaded runtime")
    if len(ctx.attr.srcs) != len(ctx.attr.artifacts):
        fail("runtime bundle sources and artifact descriptors differ in length")
    if not GCC_RELEASE_SOURCES and any([json.decode(artifact)["name"].startswith("libstdcxx/") for artifact in ctx.attr.artifacts]):
        fail("Publish libstdc++ runtimes from indexed GCC release sources, not a custom GCC source override")

    # py_binary's default bootstrap can require a system python3 before it
    # reaches its configured interpreter. These standalone producer scripts
    # need only the selected runtime and stdlib, not that bootstrap launcher.
    # The target Python runtime can be a foreign executable when cross-building.
    # Resolve this public forwarding target in the action's exec configuration;
    # the exec-tools toolchain selects the corresponding execution platform.
    python = ctx.attr._python_toolchain[platform_common.ToolchainInfo].py3_runtime
    interpreter = (python.interpreter or python.interpreter_path) if python else None
    if not interpreter:
        fail("Runtime publication requires a configured Python 3 interpreter")
    python_files = python.files or depset()
    artifacts = {}
    inputs = []
    input_files = []
    notices = []
    for target in ctx.attr.notice_files:
        files = target[DefaultInfo].files.to_list()
        if not files:
            fail("Runtime notice target contains no files: " + str(target.label))
        for file in files:
            if file.is_directory:
                fail("Runtime notices must be individual files: " + file.path)
            path = "licenses/" + file.basename
            inputs.append({"source": file.path, "destination": path})
            input_files.append(file)
            notices.append(path)
    for index, (target, encoded) in enumerate(zip(ctx.attr.srcs, ctx.attr.artifacts)):
        artifact = json.decode(encoded)
        if artifact["name"] in artifacts:
            fail("Duplicate runtime artifact: " + artifact["name"])
        files = target[DefaultInfo].files.to_list()
        if artifact["kind"] == "directory" and DirectoryInfo in target:
            directory = target[DirectoryInfo]
            files = directory.transitive_files.to_list()
            prefix = directory.path.rstrip("/") + "/"
            for file in files:
                if file.path == directory.path and file.is_directory:
                    inputs.append({"source": file.path, "destination": artifact["path"]})
                elif file.path.startswith(prefix):
                    inputs.append({"source": file.path, "destination": artifact["path"] + "/" + file.path.removeprefix(prefix)})
                else:
                    fail("{} is outside header directory {}".format(file.path, directory.path))
        elif len(files) != 1:
            fail("{} must produce exactly one runtime file/directory, got {}".format(target.label, files))
        else:
            inputs.append({
                "source": files[0].path,
                "destination": artifact["path"],
                # musl's shared libc doubles as the ELF interpreter. Unix
                # loaders must remain executable after archive extraction.
                "executable": artifact["kind"] == "shared",
            })
        descriptor = {"kind": artifact["kind"], "path": artifact["path"]}
        if artifact["kind"] == "shared" and ctx.attr.target_triple.endswith("-apple-darwin"):
            symbols = ctx.actions.declare_directory(ctx.label.name + ".symbols/" + str(index) + "/" + files[0].basename + ".dSYM")
            objects = target[_RuntimeDebugInputsInfo].files if _RuntimeDebugInputsInfo in target else depset()
            ctx.actions.run(
                executable = interpreter,
                arguments = [ctx.file._dsymutil_driver.path, ctx.executable._dsymutil.path, files[0].path, symbols.path],
                inputs = depset(files + [ctx.file._dsymutil_driver], transitive = [objects, python_files]),
                tools = [ctx.executable._dsymutil],
                outputs = [symbols],
                mnemonic = "RuntimeDebugSymbols",
                progress_message = "Collecting standalone debug symbols for %s" % artifact["name"],
                exec_group = _PYTHON_EXEC_GROUP,
                toolchain = _PYTHON_BUILD_TOOLCHAIN,
            )
            descriptor["debug_symbols"] = artifact["path"] + ".dSYM"
            inputs.append({"source": symbols.path, "destination": descriptor["debug_symbols"]})
            input_files.append(symbols)
        artifacts[artifact["name"]] = descriptor
        input_files.extend(files)
    profile = build_profile(ctx)
    if split_debug_requested(profile):
        fail("CANNOT PUBLISH SPLIT-DWARF RUNTIMES: DWO/DWP delivery is not implemented. Use ordinary -g runtime debug information or build runtimes from source; do not publish an archive missing its debug payload.")
    if profile["native_options"].get("unfingerprinted"):
        fail("Cannot publish a safely matching runtime profile for unfingerprinted native options: {}".format(profile["native_options"]["unfingerprinted"]))
    filename = "llvm-runtimes-{}-{}-{}-{}-{}-{}.tar.gz".format(LLVM_VERSION, ctx.attr.component, ctx.attr.variant, ctx.attr.target_triple, profile["optimization"], ctx.label.name)
    archive = ctx.actions.declare_file(filename)
    manifest = ctx.actions.declare_file(filename + ".json")
    spec = ctx.actions.declare_file(ctx.label.name + ".inputs.json")
    metadata = {
        # Target and execution recipes can produce the same native runtime.
        # The producer rule's cosmetic name must not duplicate those assets.
        "id": "llvm-runtimes-{}-{}-{}-{}-{}".format(LLVM_VERSION, ctx.attr.component, ctx.attr.variant, ctx.attr.target_triple, profile["optimization"]),
        "llvm_version": LLVM_VERSION,
        "llvm_source_sha256": LLVM_SOURCE_SHA256,
        "build_revision": RUNTIME_BUILD_REVISION,
        "target_triple": ctx.attr.target_triple,
        "component": ctx.attr.component,
        "variant": ctx.attr.variant,
        "constraint_values": ctx.attr.constraint_values,
        "flag_values": ctx.attr.flag_values,
        "build_profile": profile,
        "build_provenance": {
            "bazel_version": BAZEL_VERSION,
            "runtime_compilation_mode": profile["compilation_mode"],
        },
        "features": {
            "supported": ctx.attr.supported_features,
            "unsupported": [feature for feature in RUNTIME_FEATURES if feature not in ctx.attr.supported_features],
            "required": ctx.attr.required_features,
            "incompatible": json.decode(ctx.attr.incompatible_features),
        },
        "artifacts": artifacts,
        "notices": sorted({path: True for path in notices}),
    }
    errors = catalog_errors({"schema_version": 1, "archives": [dict(metadata, sha256 = "0" * 64, url = "https://producer.invalid/archive.tar.gz")]})
    if errors:
        fail("Invalid runtime bundle metadata:\n" + "\n".join(errors))
    ctx.actions.write(spec, json.encode({
        "metadata": metadata,
        "inputs": inputs,
        "base_url": ctx.attr.base_url or "https://github.com/hermeticbuild/hermetic-llvm/releases/download/runtimes-{}-{}/".format(LLVM_VERSION, RUNTIME_BUILD_REVISION),
    }))
    ctx.actions.run(
        executable = interpreter,
        arguments = [ctx.file._packager.path, "--spec", spec.path, "--archive", archive.path, "--manifest", manifest.path],
        inputs = depset([spec, ctx.file._packager] + input_files, transitive = [python_files]),
        outputs = [archive, manifest],
        mnemonic = "RuntimeArchive",
        progress_message = "Packaging %s target runtimes" % ctx.attr.component,
        exec_group = _PYTHON_EXEC_GROUP,
        toolchain = _PYTHON_BUILD_TOOLCHAIN,
    )
    return [
        DefaultInfo(files = depset([archive, manifest])),
        OutputGroupInfo(archive = depset([archive]), manifest = depset([manifest])),
        RuntimeBundleInfo(metadata = metadata),
    ]

runtime_bundle = rule(
    implementation = _runtime_bundle_impl,
    attrs = {
        "srcs": attr.label_list(mandatory = True, allow_files = True, cfg = runtime_build_configuration, aspects = [_runtime_debug_inputs]),
        "artifacts": attr.string_list(mandatory = True),
        "notice_files": attr.label_list(allow_files = True, doc = "License/notice files or filegroups, installed under licenses/ by basename."),
        "component": attr.string(mandatory = True),
        "variant": attr.string(default = "default"),
        "target_triple": attr.string(mandatory = True),
        "constraint_values": attr.string_list(mandatory = True),
        "flag_values": attr.string_dict(),
        "supported_features": attr.string_list(),
        "required_features": attr.string_list(),
        "incompatible_features": attr.string(default = "[]"),
        "base_url": attr.string(),
        "_packager": attr.label(default = ":package.py", allow_single_file = [".py"]),
        "_dsymutil": attr.label(default = "//tools:dsymutil", allow_files = True, executable = True, cfg = config.exec(_PYTHON_EXEC_GROUP)),
        "_dsymutil_driver": attr.label(default = ":debug_symbols.py", allow_single_file = [".py"]),
        "_python_toolchain": attr.label(
            default = "@rules_python//python:current_py_toolchain",
            cfg = config.exec(_PYTHON_EXEC_GROUP),
            providers = [platform_common.ToolchainInfo],
        ),
        "_allow_downloads": attr.label(default = "//config:runtime_allow_download"),
    } | PROFILE_ATTRS,
    fragments = ["apple"],
    exec_groups = {_PYTHON_EXEC_GROUP: exec_group(toolchains = [_PYTHON_BUILD_TOOLCHAIN])},
)

def _execution_bundle_impl(ctx):
    bundle = ctx.attr.bundle
    target = ctx.attr.target_bundle

    # Evaluate the real execution configuration first. Only reuse a target
    # archive if *all* source/ABI/profile/capability/provenance metadata matches.
    # Native roles can have different Mach-O debug-map paths despite identical
    # runtime policies; choose one source package rather than rewriting binaries
    # or silently overwriting an immutable asset with different bytes.
    if target and target[RuntimeBundleInfo].metadata == bundle[RuntimeBundleInfo].metadata:
        bundle = target
    return [bundle[DefaultInfo], bundle[OutputGroupInfo], bundle[RuntimeBundleInfo]]

_execution_bundle = rule(
    implementation = _execution_bundle_impl,
    attrs = {
        "bundle": attr.label(mandatory = True, cfg = "exec", providers = [RuntimeBundleInfo]),
        "target_bundle": attr.label(providers = [RuntimeBundleInfo]),
    },
)

def runtime_execution_bundle(name, target_bundle = None, **kwargs):
    """Publish the real execution configuration, including its platform/flags.

    Simulating this by setting compilation_mode=opt in the target configuration
    misses host sanitizer selection and the execution platform in cross-builds.
    An optional target_bundle is reused only when its complete metadata matches
    the execution recipe. Do not supply an incompatible target-platform bundle.
    """
    runtime_bundle(name = name + ".bundle", **kwargs)
    _execution_bundle(name = name, bundle = ":" + name + ".bundle", target_bundle = target_bundle, tags = ["manual"])
