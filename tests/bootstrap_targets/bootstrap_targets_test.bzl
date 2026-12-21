"""Tests which targets the bootstrap toolchains serve."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//toolchain/bootstrap:targets.bzl", "bootstrap_targets")

_TARGETS = [
    ("linux", "x86_64"),
    ("linux", "ppc"),
    ("linux", "ppc64le"),
]

_X86_64 = ("linux", "x86_64")
_RISCV64 = ("linux", "riscv64")

def _bootstrap_targets_test_impl(ctx):
    env = unittest.begin(ctx)

    # Without the PowerPC backend, no execution platform serves PowerPC.
    for exec_platform in [_X86_64, _RISCV64]:
        for default_execs in [True, False]:
            asserts.equals(
                env,
                [_X86_64],
                bootstrap_targets(exec_platform, _TARGETS, default_execs = default_execs, llvm_targets = ["X86"]),
            )

    # With it, the supported execution platforms serve PowerPC.
    asserts.equals(
        env,
        _TARGETS,
        bootstrap_targets(_X86_64, _TARGETS, default_execs = True, llvm_targets = ["PowerPC", "X86"]),
    )

    # The other default execution platforms leave PowerPC to other toolchains,
    # but keep serving the targets they served before.
    asserts.equals(
        env,
        [_X86_64],
        bootstrap_targets(_RISCV64, _TARGETS, default_execs = True, llvm_targets = ["PowerPC", "X86"]),
    )

    # An explicitly requested execution platform serves PowerPC.
    asserts.equals(
        env,
        _TARGETS,
        bootstrap_targets(_RISCV64, _TARGETS, default_execs = False, llvm_targets = ["PowerPC", "X86"]),
    )

    return unittest.end(env)

bootstrap_targets_test = unittest.make(_bootstrap_targets_test_impl)
