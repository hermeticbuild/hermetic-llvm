load("//constraints/libc:libc_versions.bzl", "LIBCS", "glibc_supported")

ARCH_ALIASES = {
    "x86_64": ["amd64"],
    "aarch64": ["arm64"],
    "riscv64": [],
    "s390x": [],
    "armv7": [],
    "ppc": [],
    "ppc64le": [],
}

SUPPORTED_TARGETS = [
    ("macos", "x86_64"),
    ("macos", "aarch64"),
    ("linux", "x86_64"),
    ("linux", "aarch64"),
    ("linux", "riscv64"),
    ("linux", "s390x"),
    ("linux", "armv7"),
    ("linux", "ppc"),
    ("linux", "ppc64le"),
    ("windows", "x86_64"),
    ("windows", "aarch64"),
    ("uefi", "x86_64"),
    ("uefi", "aarch64"),
    ("none", "bpfeb"),
    ("none", "bpfel"),
    ("none", "wasm32"),
    ("none", "wasm64"),
    ("wasi", "wasm32"),
]

SUPPORTED_EXECS = [
    ("macos", "x86_64"),
    ("macos", "aarch64"),
    ("linux", "x86_64"),
    ("linux", "aarch64"),
    ("windows", "x86_64"),
    ("windows", "aarch64"),
]

# Stage 0 MSVC target toolchains can use every published execution compiler.
# Windows execution selects the existing GNU/MinGW-built LLVM archive; clang-cl
# still emits the explicit MSVC target configured by the target toolchain.
MSVC_TARGET_STAGE0_SUPPORTED_EXECS = SUPPORTED_EXECS

# Source-built bootstrap compilers use the same supported execution platforms
# as their Stage 0 seeds.
MSVC_TARGET_BOOTSTRAP_SUPPORTED_EXECS = SUPPORTED_EXECS

WINDOWS_TARGETS = [target for target in SUPPORTED_TARGETS if target[0] == "windows"]

LIBC_SUPPORTED_TARGETS = [
    ("linux", "x86_64"),
    ("linux", "aarch64"),
    ("linux", "riscv64"),
    ("linux", "s390x"),
    ("linux", "armv7"),
]

MUSL_ONLY_TARGETS = [
    ("linux", "ppc"),
    ("linux", "ppc64le"),
]

# The published prebuilt compilers lack the PowerPC backend. Register no
# prebuilt toolchain for these targets until the default release includes it.
PREBUILT_UNSUPPORTED_TARGETS = [
    ("linux", "ppc"),
    ("linux", "ppc64le"),
]

# Targets whose LLVM backend a module must request with llvm.configure() for a
# source-built compiler to support them. Other targets keep their existing
# bootstrap behavior.
TARGET_BACKENDS = {
    ("linux", "ppc"): "PowerPC",
    ("linux", "ppc64le"): "PowerPC",
}

# Every (os, cpu, libc) combination with a libc-specific platform.
LIBC_AWARE_TARGETS = [
    (target_os, target_cpu, libc)
    for (target_os, target_cpu) in LIBC_SUPPORTED_TARGETS
    for libc in LIBCS
    if not libc.startswith("gnu.") or glibc_supported(target_cpu, libc[4:])
] + [
    (target_os, target_cpu, "musl")
    for (target_os, target_cpu) in MUSL_ONLY_TARGETS
]

def target_runtime_constraints(target_os, target_cpu):
    """Returns the libc and C++ library constraints a toolchain for this target requires.

    The musl-only targets have no libstdc++ support, so their toolchains also
    require libc++ and leave libstdc++ platforms to other toolchains.
    """
    if (target_os, target_cpu) in MUSL_ONLY_TARGETS:
        return [
            "@llvm//constraints/cxxstdlib:libcxx",
            "@llvm//constraints/libc:musl",
        ]
    return []
