"""Versioned, provider-neutral catalog of target runtime archives.

This file intentionally has no repository or analysis dependencies: producers,
the module extension and unit tests share the same schema and matching rules.
"""

load("//config:instrumentation.bzl", "INSTRUMENTATION_SETTINGS")

# Advance once relative to the merged baseline when runtime build policy changes,
# not for successive iterations of the same change.
RUNTIME_BUILD_REVISION = "1"

RUNTIME_FEATURES = INSTRUMENTATION_SETTINGS

def runtime_features(values):
    """Application personality flags are forcibly disabled by runtime rules."""
    return sorted([value for value in values if value not in ["no_exceptions", "no_rtti", "omit_frame_pointer"]])

def _split_debug_option(value):
    if type(value) != "string":
        return False

    # The cc1 options also emit external DWOs through -Xclang and -Wp, without
    # the driver's -gsplit-dwarf spelling. Do not publish a skeleton alone.
    options = value.removeprefix("-Wp,").split(",") if value.startswith("-Wp,") else [value.removeprefix("-Xclang=")]
    return any([
        option.startswith("-gsplit-dwarf") or option.split("=")[0] in ["-split-dwarf-file", "-split-dwarf-output"]
        for option in options
    ])

def split_debug_requested(profile):
    """Check whether the runtime requires split-DWARF delivery, not just -g.

    Args:
        profile: The normalized runtime build profile.

    Returns:
        True for active runtime fission modes or explicit split-DWARF options.
    """
    native = profile.get("native_options", {})
    fission = native.get("fission", []) if type(native) == "dict" else []
    if type(fission) == "list" and profile.get("compilation_mode") in fission:
        return True
    options = profile.get("options", {})
    if type(options) != "dict":
        return False
    return any([
        _split_debug_option(value)
        for name in ["copts", "cxxopts", "conlyopts"]
        for value in (options.get(name, []) if type(options.get(name, [])) == "list" else [])
    ])

def profile_errors(profile):
    """Validate the explicit profile of a generic or tuned runtime.

    Returns:
        A list of validation error messages; empty for a valid profile.
    """
    if type(profile) != "dict":
        return ["build_profile must be an object"]
    errors = []
    for key in ["features", "disabled_features"]:
        if type(profile.get(key)) != "list" or any([type(v) != "string" for v in profile.get(key, [])]):
            errors.append("build_profile.{} must be a string list".format(key))
    for key in ["optimization", "compilation_mode", "macos_minimum_os"]:
        if type(profile.get(key)) != "string" or not profile.get(key):
            errors.append("build_profile requires " + key)
    if profile.get("optimization") not in ["optimized", "debug"]:
        errors.append("build_profile.optimization must be optimized or debug")
    if profile.get("compilation_mode") not in ["fastbuild", "opt", "dbg"]:
        errors.append("build_profile.compilation_mode must be fastbuild, opt or dbg")
    options = profile.get("options", {})
    if type(profile.get("native_options")) != "dict":
        errors.append("build_profile.native_options must be an object")
    elif "fission" in profile["native_options"]:
        fission = profile["native_options"]["fission"]
        if type(fission) != "list" or any([mode not in ["fastbuild", "opt", "dbg"] for mode in fission]):
            errors.append("build_profile.native_options.fission must list compilation modes")
    if type(profile.get("settings", {})) != "dict":
        errors.append("build_profile.settings must be an object")
    if type(options) != "dict":
        return errors + ["build_profile.options must be an object"]
    for key in ["copts", "cxxopts", "conlyopts", "linkopts"]:
        if type(options.get(key)) != "list" or any([type(v) != "string" for v in options.get(key, [])]):
            errors.append("build_profile.options.{} must be an ordered string list".format(key))
    if split_debug_requested(profile):
        errors.append("split-DWARF runtime archives are not supported: DWO/DWP delivery is not implemented")
    return errors

def profiles_match(published, requested):
    """Exact ordered-option matching; never guess optimization/ISA equivalence."""
    return not split_debug_requested(requested) and not requested.get("native_options", {}).get("unfingerprinted") and published == requested

def _profile_key(profile):
    return json.encode({
        key: {k: value[k] for k in sorted(value)} if type(value) == "dict" else value
        for key, value in sorted(profile.items())
    })

def _features_overlap(first, second):
    required = list({value: True for value in first.get("required", []) + second.get("required", [])})
    return features_match(first, required) and features_match(second, required)

def feature_errors(features):
    """Validate explicit capabilities, required instrumentation and combinations.

    Returns:
        A list of capability errors; empty for a valid declaration.
    """
    if type(features) != "dict" or type(features.get("supported")) != "list":
        return ["features requires a supported feature list"]
    errors = []
    for key in ["supported", "required", "unsupported"]:
        values = features.get(key, [])
        if type(values) != "list" or any([value not in RUNTIME_FEATURES for value in values]):
            errors.append("features.{} must list known runtime features".format(key))
    if errors:
        return errors
    supported = features["supported"]
    if any([value not in supported for value in features.get("required", [])]):
        errors.append("required features must also be supported")
    if any([value in supported for value in features.get("unsupported", [])]):
        errors.append("a feature cannot be both supported and unsupported")
    combinations = features.get("incompatible", [])
    if type(combinations) != "list" or any([
        type(combination) != "list" or len(combination) < 2 or any([value not in RUNTIME_FEATURES for value in combination])
        for combination in combinations
    ]):
        errors.append("features.incompatible must list combinations of at least two known features")
    return errors

def features_match(features, active):
    """Unknown/unadvertised features and incompatible combinations miss."""
    return not any([value not in features["supported"] for value in active]) and not any([
        value not in active
        for value in features.get("required", [])
    ]) and not any([
        all([value in active for value in combination])
        for combination in features.get("incompatible", [])
    ])

def _sha256(value):
    return type(value) == "string" and len(value) == 64 and all([c in "0123456789abcdef" for c in value.elems()])

def _relative_path(path):
    # Colons are drive/stream separators on Windows and label separators in
    # generated BUILD files, even when POSIX considers the path relative.
    return type(path) == "string" and path and not path.startswith("/") and "\\" not in path and ":" not in path and all([part not in ["", ".", ".."] for part in path.split("/")])

def catalog_errors(catalog):
    """Validate schema and selector ambiguity without fetching archives.

    Returns:
        A list of catalog errors; empty for a valid index.
    """
    if type(catalog) != "dict" or catalog.get("schema_version") != 1 or type(catalog.get("archives")) != "list":
        return ["runtime catalog requires schema_version = 1 and an archives list"]
    errors = []
    ids = {}
    selections = {}
    for entry in catalog["archives"]:
        if type(entry) != "dict":
            errors.append("runtime archive must be an object")
            continue
        identity = entry.get("id", "")
        if type(identity) != "string" or not identity or any([c not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-" for c in identity.elems()]):
            errors.append("runtime archive id must be a nonempty filename-safe string")
            continue
        if identity in ids:
            errors.append("duplicate runtime archive id: " + identity)
        ids[identity] = True
        for key in ["llvm_version", "build_revision", "target_triple", "component", "variant", "url"]:
            if type(entry.get(key)) != "string" or not entry.get(key):
                errors.append("{} requires a nonempty {}".format(identity, key))
        for key in ["sha256", "llvm_source_sha256"]:
            if not _sha256(entry.get(key)):
                errors.append("{} requires a hexadecimal SHA-256 for {}".format(identity, key))
        if type(entry.get("build_provenance", {})) != "dict":
            errors.append(identity + " build_provenance must be an object")
        notices = entry.get("notices", [])
        if type(notices) != "list" or any([not _relative_path(path) for path in notices]):
            errors.append(identity + " notices must list relative archive paths")
        elif len({path: True for path in notices}) != len(notices):
            errors.append(identity + " has duplicate notice paths")
        capability_errors = feature_errors(entry.get("features")) + profile_errors(entry.get("build_profile"))
        errors.extend([identity + ": " + error for error in capability_errors])
        if capability_errors:
            continue
        constraints = entry.get("constraint_values")
        if type(constraints) != "list" or not constraints or any([type(c) != "string" for c in constraints]):
            errors.append(identity + " requires constraint_values")
            continue
        if not any([c.startswith("@platforms//os:") for c in constraints]) or not any([c.startswith("@platforms//cpu:") for c in constraints]):
            errors.append(identity + " requires explicit target OS and CPU constraints")
        flags = entry.get("flag_values", {})
        if type(flags) != "dict" or any([type(k) != "string" or type(v) != "string" for k, v in flags.items()]):
            errors.append(identity + " flag_values must map setting labels to strings")
            continue
        if type(entry.get("strip_prefix", "")) != "string":
            errors.append(identity + " strip_prefix must be a string")
        artifacts = entry.get("artifacts")
        if type(artifacts) != "dict" or not artifacts:
            errors.append(identity + " requires an artifacts map")
            continue
        if any([key.startswith("libcxx/") for key in artifacts]) and "@llvm//constraints/cxxstdlib:libcxx" not in constraints:
            errors.append(identity + " libc++ artifacts require the libcxx constraint")
        if any([key.startswith("libstdcxx/") for key in artifacts]):
            if not any([c.startswith("@llvm//constraints/cxxstdlib:libstdcxx.") for c in constraints]):
                errors.append(identity + " libstdc++ artifacts require an exact GCC version constraint")
            if not any([c.startswith("@llvm//constraints/libc:") for c in constraints]):
                errors.append(identity + " libstdc++ artifacts require an explicit libc ABI constraint")
        if any([key.startswith("musl/") for key in artifacts]):
            if "@platforms//os:linux" not in constraints or "@llvm//constraints/libc:musl" not in constraints:
                errors.append(identity + " musl artifacts require Linux and the musl libc constraint")
        signature = json.encode([
            entry.get("llvm_version"),
            entry.get("llvm_source_sha256"),
            entry.get("build_revision"),
            sorted(constraints),
            {key: flags[key] for key in sorted(flags)},
            _profile_key(entry["build_profile"]),
        ])
        for artifact, spec in artifacts.items():
            if not _relative_path(artifact) or type(spec) != "dict" or not _relative_path(spec.get("path")) or spec.get("kind") not in ["static", "shared", "file", "directory"]:
                errors.append("{} has an invalid artifact: {}".format(identity, artifact))
                continue
            if "debug_symbols" in spec and (spec["kind"] != "shared" or "@platforms//os:macos" not in constraints or not _relative_path(spec["debug_symbols"]) or spec["debug_symbols"] != spec["path"] + ".dSYM"):
                errors.append("{} requires an adjacent Darwin shared-library dSYM for {}".format(identity, artifact))
            key = signature + artifact
            for previous in selections.get(key, []):
                if _features_overlap(previous["features"], entry["features"]):
                    errors.append("ambiguous runtime artifact {} in {} and {}".format(artifact, previous["id"], identity))
            selections.setdefault(key, []).append(entry)
    return errors

def compatible_archives(catalog, llvm_version, llvm_source_sha256, build_revision = RUNTIME_BUILD_REVISION):
    """Only exact source/build matches are candidates; custom sources miss."""
    return [
        entry
        for entry in catalog["archives"]
        if entry["llvm_version"] == llvm_version and
           entry["llvm_source_sha256"] == llvm_source_sha256 and
           entry["build_revision"] == build_revision
    ]
