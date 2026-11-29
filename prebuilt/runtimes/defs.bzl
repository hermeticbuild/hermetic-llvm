"""Build/install runtime components in a compiler-independent archive layout."""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@bazel_skylib//rules/directory:providers.bzl", "DirectoryInfo")
load("@gcc//:source.bzl", "GCC_RELEASE_SOURCES")
load("@llvm_version//:version.bzl", "LLVM_SOURCE_SHA256", "LLVM_VERSION")
load("//runtimes/prebuilt:catalog.bzl", "RUNTIME_BUILD_REVISION", "RUNTIME_FEATURES", "catalog_errors")
load("//runtimes/prebuilt:profile.bzl", "PROFILE_ATTRS", "build_profile")

def _runtime_bundle_impl(ctx):
    if not LLVM_SOURCE_SHA256:
        fail("Publish runtimes from indexed release sources, not a custom LLVM source override")
    if ctx.attr._allow_downloads[BuildSettingInfo].value:
        fail("Runtime publication requires --@llvm//config:runtime_allow_download=false; never repackage a downloaded runtime")
    if len(ctx.attr.srcs) != len(ctx.attr.artifacts):
        fail("runtime bundle sources and artifact descriptors differ in length")
    if not GCC_RELEASE_SOURCES and any([json.decode(artifact)["name"].startswith("libstdcxx/") for artifact in ctx.attr.artifacts]):
        fail("Publish libstdc++ runtimes from indexed GCC release sources, not a custom GCC source override")
    artifacts = {}
    inputs = []
    input_files = []
    for target, encoded in zip(ctx.attr.srcs, ctx.attr.artifacts):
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
        artifacts[artifact["name"]] = {"kind": artifact["kind"], "path": artifact["path"]}
        input_files.extend(files)
    profile = build_profile(ctx)
    if profile["native_options"].get("unfingerprinted"):
        fail("Cannot publish a safely matching runtime profile for unfingerprinted native options: {}".format(profile["native_options"]["unfingerprinted"]))
    filename = "llvm-runtimes-{}-{}-{}-{}-{}-{}.tar.gz".format(LLVM_VERSION, ctx.attr.component, ctx.attr.variant, ctx.attr.target_triple, profile["optimization"], ctx.label.name)
    archive = ctx.actions.declare_file(filename)
    manifest = ctx.actions.declare_file(filename + ".json")
    spec = ctx.actions.declare_file(ctx.label.name + ".inputs.json")
    metadata = {
        "id": filename.removesuffix(".tar.gz"),
        "llvm_version": LLVM_VERSION,
        "llvm_source_sha256": LLVM_SOURCE_SHA256,
        "build_revision": RUNTIME_BUILD_REVISION,
        "target_triple": ctx.attr.target_triple,
        "component": ctx.attr.component,
        "variant": ctx.attr.variant,
        "constraint_values": ctx.attr.constraint_values,
        "flag_values": ctx.attr.flag_values,
        "build_profile": profile,
        "features": {
            "supported": ctx.attr.supported_features,
            "unsupported": [feature for feature in RUNTIME_FEATURES if feature not in ctx.attr.supported_features],
            "required": ctx.attr.required_features,
            "incompatible": json.decode(ctx.attr.incompatible_features),
        },
        "artifacts": artifacts,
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
        executable = ctx.executable._packager,
        arguments = ["--spec", spec.path, "--archive", archive.path, "--manifest", manifest.path],
        inputs = depset([spec] + input_files),
        outputs = [archive, manifest],
        mnemonic = "RuntimeArchive",
        progress_message = "Packaging %s target runtimes" % ctx.attr.component,
    )
    return [DefaultInfo(files = depset([archive, manifest])), OutputGroupInfo(archive = depset([archive]), manifest = depset([manifest]))]

runtime_bundle = rule(
    implementation = _runtime_bundle_impl,
    attrs = {
        "srcs": attr.label_list(mandatory = True, allow_files = True),
        "artifacts": attr.string_list(mandatory = True),
        "component": attr.string(mandatory = True),
        "variant": attr.string(default = "default"),
        "target_triple": attr.string(mandatory = True),
        "constraint_values": attr.string_list(mandatory = True),
        "flag_values": attr.string_dict(),
        "supported_features": attr.string_list(),
        "required_features": attr.string_list(),
        "incompatible_features": attr.string(default = "[]"),
        "base_url": attr.string(),
        "_packager": attr.label(default = ":package", executable = True, cfg = "exec"),
        "_allow_downloads": attr.label(default = "//config:runtime_allow_download"),
    } | PROFILE_ATTRS,
    fragments = ["apple"],
)

_execution_bundle = rule(
    implementation = lambda ctx: [ctx.attr.bundle[DefaultInfo]],
    attrs = {"bundle": attr.label(mandatory = True, cfg = "exec")},
)

def runtime_execution_bundle(name, **kwargs):
    """Publish the real execution configuration, including its platform/flags.

    Simulating this by setting compilation_mode=opt in the target configuration
    misses host sanitizer selection and the execution platform in cross-builds.
    """
    runtime_bundle(name = name + ".bundle", **kwargs)
    _execution_bundle(name = name, bundle = ":" + name + ".bundle", tags = ["manual"])
