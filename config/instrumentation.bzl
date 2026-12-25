"""LLVM instrumentation settings in compiler and linker flag order."""

SANITIZERS = [
    "ubsan",
    "cfi",
    "msan",
    "dfsan",
    "nsan",
    "safestack",
    "rtsan",
    "tysan",
    "tsan",
    "asan",
    "lsan",
]

INSTRUMENTATION_SETTINGS = SANITIZERS + [
    "xray",
    "fuzzer",
]
