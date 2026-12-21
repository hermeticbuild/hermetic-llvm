"""The targets whose backend a source-built compiler includes."""

load("@llvm_version//:targets.bzl", "LLVM_TARGETS")
load("//platforms:common.bzl", "TARGET_BACKENDS")

def with_configured_backends(targets):
    """Drops the targets whose backend no llvm.configure() requested.

    Args:
        targets: List of (os, cpu) tuples.

    Returns:
        The targets a source-built compiler can generate code for.
    """
    return [
        target
        for target in targets
        if target not in TARGET_BACKENDS or TARGET_BACKENDS[target] in LLVM_TARGETS
    ]
