"""Bazel C and C++ targets for the Cosmopolitan libraries."""

load("@bazel_lib//lib:copy_to_directory.bzl", "copy_to_directory")
load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load("@with_cfg.bzl", "with_cfg")
load("//toolchain/bootstrap:transition_settings.bzl", "LLVM_TOOLS")
load("//toolchain/runtimes:with_cfg_runtimes_common.bzl", "configure_builder_for_runtimes")
load(":sources.bzl", "libcosmo_sources", "libcxx_sources", "openmp_cxx_sources")

def _objects(deps):
    objects = []
    for dep in deps:
        for linker_input in dep[CcInfo].linking_context.linker_inputs.to_list():
            for library in linker_input.libraries:
                objects.extend(library.objects or library.pic_objects)
    return objects

def _cosmo_archive_impl(ctx):
    objects = _objects(ctx.attr.deps) + ctx.files.extra_objects
    archive = ctx.actions.declare_file("lib" + ctx.label.name + ".a")
    args = ctx.actions.args()
    args.add("rcsD")
    args.add(archive)
    args.add_all(objects)
    args.use_param_file("@%s")
    ctx.actions.run(
        executable = ctx.attr.archiver[DefaultInfo].files_to_run,
        inputs = objects,
        arguments = [args],
        outputs = [archive],
        mnemonic = "CosmopolitanArchive",
    )
    return DefaultInfo(files = depset([archive]))

_cosmo_archive = rule(
    implementation = _cosmo_archive_impl,
    attrs = {
        "archiver": attr.label(executable = True, cfg = "exec", mandatory = True),
        "deps": attr.label_list(providers = [CcInfo]),
        "extra_objects": attr.label_list(allow_files = [".o"]),
    },
)

def _named_members_impl(ctx):
    members = []
    for obj in _objects(ctx.attr.deps):
        # llvm-ar replaces members by basename, even under --force_pic.
        name = obj.basename.removesuffix(".o").removesuffix(".pic") + ".o"
        member = ctx.actions.declare_file(ctx.label.name + "/" + name)
        ctx.actions.symlink(output = member, target_file = obj)
        members.append(member)
    return DefaultInfo(files = depset(members))

_named_members = rule(
    implementation = _named_members_impl,
    attrs = {"deps": attr.label_list(providers = [CcInfo])},
)

def _runtime_builder(runtime_rule, stage):
    # Applications, SDK tools and llvm.com share one runtime build per CPU.
    builder = configure_builder_for_runtimes(with_cfg(runtime_rule), "stage0")
    builder.set(Label("//toolchain:bootstrap_stage"), stage)
    builder.set("compilation_mode", "opt")
    builder.set(Label("//config:nostdincxx"), False)
    builder.set(Label("//config:nostdlibxx"), False)
    return builder

_builder = _runtime_builder(_cosmo_archive, "stage1_from_source")
_builder.set(Label("@llvm-project//llvm:driver-tools"), LLVM_TOOLS)

# with_cfg may create a separate alias rule on older Bazel versions.
# buildifier: disable=unused-variable
_cosmo_static_library, _cosmo_static_library_internal = _builder.build()

# buildifier: disable=unused-variable
_replacement_members, _replacement_members_internal = _runtime_builder(_named_members, "stage0_prebuilt_seed").build()

# buildifier: disable=unused-variable
cosmo_lib_directory, _lib_directory_internal = _runtime_builder(copy_to_directory, "stage0_prebuilt_seed").build()

_tool = configure_builder_for_runtimes(with_cfg(cc_binary), "complete")
_tool.set(Label("//toolchain:bootstrap_stage"), select({
    Label("//constraints/libc:cosmo_source"): "stage1_from_source",
    "//conditions:default": "stage0_prebuilt_seed",
}))
_tool.set("compilation_mode", "opt")

# buildifier: disable=unused-variable
_sdk_binary, _sdk_binary_internal = _tool.build()

def cosmo_sdk_tool(name, extra_srcs):
    """Builds a Cosmopolitan SDK tool using the selected SDK."""
    _sdk_binary(
        name = name,
        srcs = ["tool/build/" + name + ".c"] + extra_srcs,
        conlyopts = ["-std=gnu23"],
        copts = [
            "-D_COSMO_SOURCE",
            "-iquote" + native.package_relative_label(":headers").workspace_root,
        ],
        tags = ["manual"],
        target_compatible_with = ["@llvm//constraints/libc:cosmo"],
        visibility = ["//visibility:public"],
        deps = [":headers"] + ([":sdk_deflate"] if name in ["apelink", "zipobj"] else []),
    )

def _object_libraries(name, groups):
    libraries = []
    root = native.package_relative_label(":headers").workspace_root
    common = [
        "-O2",
        "-D_COSMO_SOURCE",
        '-DMODE=\\"opt\\"',
        "-DSYSDEBUG",
        "-fno-pie",
        "-fno-stack-protector",
        "-fno-common",
        "-fno-omit-frame-pointer",
        "-mno-omit-leaf-frame-pointer",
        "-fno-optimize-sibling-calls",
        "-fno-semantic-interposition",
        "-ffunction-sections",
        "-fdata-sections",
        "-nostdlibinc",
        "-isystem" + root + "/libc/isystem",
        "-include",
        root + "/libc/integral/normalize.inc",
        "-iquote" + root,
        "-Wa,-I" + root,
        "-Wno-unknown-pragmas",
        "-Wno-unknown-warning-option",
        "-Qunused-arguments",
    ] + select({
        "@platforms//cpu:x86_64": [
            "-mno-red-zone",
            "-mno-tls-direct-seg-refs",
        ],
        "@platforms//cpu:aarch64": [
            "-ffixed-x18",
            "-ffixed-x28",
            "-fsigned-char",
        ],
    })
    for i, (flags, srcs) in enumerate(groups):
        library = "%s_objects_%d" % (name, i)
        cc_library(
            name = library,
            srcs = srcs,
            copts = common + [flag for flag in flags if not flag.startswith("-std=")],
            conlyopts = ["-std=gnu17" if "-std=gnu17" in flags else "-std=gnu23", "-Wno-pointer-sign"],
            cxxopts = [
                "-std=gnu++23",
                "-nostdinc++",
                "-Wno-narrowing",
                "-I" + root + "/third_party/libcxx",
            ],
            deps = [":headers"],
            features = ["-layering_check", "-use_module_maps"],
            linkstatic = True,
            target_compatible_with = ["@llvm//constraints/libc:cosmo"],
            visibility = ["//visibility:private"],
        )
        libraries.append(":" + library)
    return libraries

def _archive(name, libraries, extra_objects = []):
    _cosmo_static_library(
        name = name,
        archiver = ":archive_llvm_ar",
        deps = libraries,
        extra_objects = extra_objects,
        visibility = ["//visibility:public"],
    )

def cosmo_libraries():
    """Builds libcosmo.a and libcxx.a from the same libc++ objects."""
    _zip_assets()
    openmp = _object_libraries("openmp", openmp_cxx_sources())
    cxx = _object_libraries("cxx", libcxx_sources())
    cosmo = _object_libraries("cosmo", libcosmo_sources())

    _archive("cxx", cxx)

    # BFD uses the first definition of operator new, from libcxx before ctl.
    _archive("cosmo", openmp + cxx + cosmo, [":zip_objects"])

    mutex = [
        "libc/intrin/pthread_mutex_lock.c",
        "libc/intrin/pthread_mutex_unlock.c",
    ]
    replacements = libcosmo_sources(only = {
        "aarch64": mutex,
        "x86_64": mutex + ["libc/runtime/clone.c", "libc/runtime/clone-xnu.S"],
    })
    _replacement_members(
        name = "replacement_members",
        deps = _object_libraries("published", replacements),
        tags = ["manual"],
        visibility = ["@cosmopolitan_sdk//:__pkg__"],
    )

def _zip_objects_impl(ctx):
    objects = []
    src_root = ctx.label.workspace_root + "/"
    entries = {src.path.removeprefix(src_root): src for src in ctx.files.srcs}
    entries.update({path: None for path in ctx.attr.directories})
    for path, src in entries.items():
        out = ctx.actions.declare_file("zip/" + path + ".zip.o")
        args = ctx.actions.args()
        args.add(ctx.file._zipobj)
        args.add("-X")
        args.add("-a", ctx.attr.cpu)
        args.add("-N", ".cosmo" if path == "libc/runtime/.cosmo" else path)
        args.add("-o", out)

        # For directories, zipobj ignores contents and normalizes any
        # searchable directory's mode to 0755. -N supplies the archive name.
        args.add(src or ".")
        ctx.actions.run(
            executable = ctx.file._loader,
            tools = [ctx.file._zipobj],
            inputs = [src] if src else [],
            outputs = [out],
            arguments = [args],
            mnemonic = "CosmopolitanZipObject",
        )
        objects.append(out)
    return DefaultInfo(files = depset(objects))

_zip_objects = rule(
    implementation = _zip_objects_impl,
    attrs = {
        "srcs": attr.label_list(allow_files = True, mandatory = True),
        "cpu": attr.string(mandatory = True),
        "directories": attr.string_list(),
        "_loader": attr.label(
            allow_single_file = True,
            cfg = "exec",
            default = "//runtimes/cosmo:ape_loader",
        ),
        "_zipobj": attr.label(
            allow_single_file = True,
            cfg = "exec",
            default = "//prebuilt/cosmo:exec_zipobj",
        ),
    },
)

def _zip_assets():
    """Converts upstream's ZIP assets to target ELF objects."""
    zoneinfo_files = native.glob(["usr/share/zoneinfo/**"])
    zoneinfo_paths = native.glob(["usr/share/zoneinfo", "usr/share/zoneinfo/**"], exclude_directories = 0)
    _zip_objects(
        name = "zip_objects",
        cpu = select({
            "@platforms//cpu:aarch64": "aarch64",
            "@platforms//cpu:x86_64": "x86_64",
        }),
        directories = [path + "/" for path in zoneinfo_paths if path not in zoneinfo_files],
        srcs = [
            "dsp/audio/cosmoaudio/cosmoaudio.c",
            "dsp/audio/cosmoaudio/cosmoaudio.dll",
            "dsp/audio/cosmoaudio/cosmoaudio.h",
            "dsp/audio/cosmoaudio/miniaudio.h",
            "libc/runtime/.cosmo",
        ] + zoneinfo_files,
    )
