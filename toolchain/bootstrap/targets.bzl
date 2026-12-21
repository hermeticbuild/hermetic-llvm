"""The targets that source-built bootstrap toolchains serve."""

load("@llvm_version//:targets.bzl", "LLVM_TARGETS")
load("//platforms:common.bzl", "SUPPORTED_EXECS", "TARGET_BACKENDS")

def bootstrap_targets(exec_platform, targets, *, default_execs, llvm_targets = LLVM_TARGETS):
    """Returns the targets that bootstrap toolchains on a platform serve.

    A source-built compiler includes only the backends that llvm.configure()
    requests, so it serves a target in TARGET_BACKENDS only when some module
    requests that target's backend. The default execution platforms outside
    SUPPORTED_EXECS have no prebuilt release or Stage 3 profile, so they also
    leave these targets to other registered toolchains. Explicitly requested
    execution platforms serve them.

    Args:
        exec_platform: (os, cpu) tuple of the execution platform.
        targets: List of (os, cpu) tuples.
        default_execs: Whether the execution platforms are the defaults.
        llvm_targets: The LLVM backends that llvm.configure() requests.

    Returns:
        The targets that the toolchains on exec_platform serve.
    """
    return [
        target
        for target in targets
        if target not in TARGET_BACKENDS or (
            TARGET_BACKENDS[target] in llvm_targets and
            (not default_execs or exec_platform in SUPPORTED_EXECS)
        )
    ]
