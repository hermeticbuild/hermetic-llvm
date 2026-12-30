"""Use the same glibc version boundary for stub generation and -l lookup."""

load("//constraints/libc:libc_versions.bzl", "DEFAULT_LIBC", "GLIBC_VERSIONS")

visibility("private")

def has_merged_pthread_dl(version):
    return tuple([int(part) for part in version.split(".")]) >= (2, 34)

def select_merged_pthread_dl(merged, separate = []):
    # Match libc_aware_target_triple for platforms without a libc constraint.
    return select({
        "//constraints/libc:gnu." + version: merged
        for version in GLIBC_VERSIONS
        if has_merged_pthread_dl(version)
    } | {
        "//constraints/libc:unconstrained": merged if has_merged_pthread_dl(DEFAULT_LIBC.removeprefix("gnu.")) else separate,
        "//conditions:default": separate,
    })
