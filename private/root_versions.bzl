"""The `versions` tag that lets the root module limit which versions an extension defines."""

def versions_tag(what, example):
    """Returns the `versions` tag class of an extension that defines one repository per version.

    Args:
        what: What a version names, such as `glibc`.
        example: An example version.

    Returns:
        The tag class.
    """
    return tag_class(
        doc = "Root-module list of the {} versions that get repositories.".format(what),
        attrs = {
            "versions": attr.string_list(
                doc = "{} versions such as `{}`. Without this tag, every supported version gets repositories.".format(what, example),
                mandatory = True,
            ),
        },
    )

def keep_versions(supported, requested, default, what):
    """Returns the supported versions that are requested, in supported order.

    Args:
        supported: Every version the extension can define.
        requested: The versions the root module asked for, or None for all of them.
        default: A version that must be kept, or None.
        what: What a version names, for error messages.

    Returns:
        The kept versions.
    """
    if requested == None:
        return supported
    for version in requested:
        if version not in supported:
            fail("Unknown {} version: {}".format(what, version))
    if default != None and default not in requested:
        fail("The {} versions must include the default {}".format(what, default))
    return [version for version in supported if version in requested]

def root_versions(module_ctx, what):
    """Returns the versions of the root module's `versions` tag, or None without one.

    Args:
        module_ctx: The module extension context.
        what: What a version names, for error messages.

    Returns:
        The requested versions, or None.
    """
    requested = None
    for mod in module_ctx.modules:
        for tag in mod.tags.versions:
            if not mod.is_root:
                fail("Only the root module may limit the {} versions".format(what))
            if requested != None:
                fail("The {} versions may only be limited once".format(what))
            requested = tag.versions
    return requested
