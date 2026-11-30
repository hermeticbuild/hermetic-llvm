"""Declare lazily fetched target runtime archives and their selection map."""

load("@bazel_features//:features.bzl", "bazel_features")
load("@bazel_tools//tools/build_defs/repo:http.bzl", "http_archive")
load("@gcc//:source.bzl", "GCC_RELEASE_SOURCES")
load("@llvm_version//:version.bzl", "LLVM_SOURCE_SHA256", "LLVM_VERSION")
load("//runtimes/prebuilt:catalog.bzl", "RUNTIME_FEATURES", "catalog_errors", "compatible_archives")

_DEFAULT_INDEX = Label("//runtimes/prebuilt:catalog.json")

def _label(value, owner = None):
    # Builtin @llvm/@platforms names are stable. // labels belong to the
    # catalog's owning module, allowing private downstream configurations.
    if owner and value.startswith("//"):
        value = "@@" + owner.repo_name + value  # buildifier: disable=canonical-repository
    label = Label(value.removeprefix("@llvm") if value.startswith("@llvm//") else value)
    return "@@{}//{}:{}".format(label.repo_name, label.package, label.name)  # buildifier: disable=canonical-repository

def _archive_build(entry):
    lines = [
        'load({}, "runtime_import")'.format(repr(_label("@llvm//runtimes/prebuilt:import.bzl"))),
        'load("@bazel_lib//lib:copy_to_directory.bzl", "copy_to_directory")',
        'load({}, "directory_info")'.format(repr(_label("@llvm//:directory.bzl"))),
        'package(default_visibility = ["//visibility:public"])',
    ]
    for artifact, spec in entry["artifacts"].items():
        name = artifact.replace("/", "__")
        path = spec["path"]
        kind = spec["kind"]
        if kind in ["static", "shared"]:
            symbols = "glob([{}], allow_empty = False)".format(repr(spec["debug_symbols"] + "/**")) if "debug_symbols" in spec else "[]"
            lines.append("runtime_import(name = {name}, kind = {kind}, library = {path}, debug_symbols = {symbols}, notice_files = {notices})".format(name = repr(name), kind = repr(kind), path = repr(path), symbols = symbols, notices = repr(entry.get("notices", []))))
        elif kind == "directory":
            lines.append("copy_to_directory(name = {name}, srcs = glob([{glob}], allow_empty = False), root_paths = [{path}])".format(name = repr(name + "_tree"), glob = repr(path + "/**"), path = repr(path)))
            lines.append("directory_info(name = {}, src = {})".format(repr(name), repr(":" + name + "_tree")))
        else:
            lines.append("filegroup(name = {}, srcs = [{}])".format(repr(name), repr(path)))
    return "\n".join(lines) + "\n"

def _selection_repo_impl(rctx):
    entries = json.decode(rctx.attr.entries)
    artifacts = {}
    lines = [
        'load("@bazel_lib//:bzl_library.bzl", "bzl_library")',
        'load({}, "runtime_feature_match")'.format(repr(_label("@llvm//runtimes/prebuilt:features.bzl"))),
        'package(default_visibility = ["//visibility:public"])',
        'bzl_library(name = "catalog", srcs = ["catalog.bzl"])',
    ]
    for number, entry in enumerate(entries):
        condition = "available_" + str(number)
        flags = dict(entry.get("flag_values", {}))
        flags[_label("@llvm//config:runtime_allow_download")] = "true"
        flags[":" + condition + "_features"] = "true"
        lines.append("runtime_feature_match(name = {}, capabilities = {}, flags = {}, build_profile = {})".format(
            repr(condition + "_features"),
            repr(json.encode(entry["features"])),
            repr({_label("@llvm//config:" + feature + "_selected_config"): feature for feature in RUNTIME_FEATURES}),
            repr(json.encode(entry["build_profile"])),
        ))
        lines.append("config_setting(name = {}, constraint_values = {}, flag_values = {})".format(
            repr(condition),
            repr([_label(value) for value in entry["constraint_values"]]),
            repr({(key if key.startswith(":") else _label(key)): value for key, value in flags.items()}),
        ))
        for artifact in entry["artifacts"]:
            artifacts.setdefault(artifact, {})[":" + condition] = entry["repository"] + "//:" + artifact.replace("/", "__")
    rctx.file("BUILD.bazel", "\n".join(lines) + "\n")
    data = ["RUNTIME_ARTIFACTS = {"]
    for artifact, choices in artifacts.items():
        data.append("    {}: {{".format(repr(artifact)))
        for condition, target in choices.items():
            data.append("        Label({}): Label({}),".format(repr(condition), repr(target)))
        data.append("    },")
    data.append("}")
    rctx.file("catalog.bzl", "\n".join(data) + "\n")

_selection_repo = repository_rule(
    implementation = _selection_repo_impl,
    attrs = {"entries": attr.string(mandatory = True)},
)

def _runtime_prebuilts_impl(mctx):
    indexes = []
    inherit = True
    for module in mctx.modules:
        if module.is_root:
            for tag in module.tags.index:
                indexes.append(tag.file)
                inherit = inherit and tag.inherit
    if inherit:
        indexes.insert(0, _DEFAULT_INDEX)
    catalog = {"schema_version": 1, "archives": []}
    for index in indexes:
        data = json.decode(mctx.read(index))
        errors = catalog_errors(data)
        if errors:
            fail("Invalid runtime catalog {}:\n{}".format(index, "\n".join(errors)))
        for entry in data["archives"]:
            # Retain the stable schema labels during validation; only generated
            # config_settings need canonical owner-relative labels.
            catalog["archives"].append(dict(entry, _owner = str(index)))
    errors = catalog_errors(catalog)
    if errors:
        fail("Invalid runtime catalog:\n" + "\n".join(errors))
    entries = []
    for number, entry in enumerate(compatible_archives(catalog, LLVM_VERSION, LLVM_SOURCE_SHA256)):
        if not GCC_RELEASE_SOURCES and any([key.startswith("libstdcxx/") for key in entry["artifacts"]]):
            continue
        entry = dict(entry)
        owner = Label(entry.pop("_owner"))
        entry["flag_values"] = {_label(k, owner): v for k, v in entry.get("flag_values", {}).items()}
        entry["constraint_values"] = [_label(value, owner) for value in entry["constraint_values"]]
        name = "runtime_archive_" + str(number)
        http_archive(
            name = name,
            urls = [entry["url"]],
            sha256 = entry["sha256"],
            strip_prefix = entry.get("strip_prefix", ""),
            build_file_content = _archive_build(entry),
        )
        entries.append(dict(entry, repository = "@" + name))
    _selection_repo(name = "runtime_prebuilts", entries = json.encode(entries))
    kwargs = {}
    if bazel_features.external_deps.extension_metadata_has_reproducible:
        kwargs["reproducible"] = True
    direct = ["runtime_prebuilts"] if any([module.is_root for module in mctx.modules]) else []
    return mctx.extension_metadata(
        root_module_direct_deps = direct if mctx.root_module_has_non_dev_dependency else [],
        root_module_direct_dev_deps = [] if mctx.root_module_has_non_dev_dependency else direct,
        **kwargs
    )

runtime_prebuilts = module_extension(
    implementation = _runtime_prebuilts_impl,
    tag_classes = {"index": tag_class(attrs = {
        "file": attr.label(mandatory = True, allow_single_file = True),
        "inherit": attr.bool(default = True, doc = "Also consult the official catalog; false makes custom catalogs exclusive."),
    })},
)
