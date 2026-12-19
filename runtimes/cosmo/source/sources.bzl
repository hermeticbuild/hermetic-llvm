"""Source membership and compile options from Cosmopolitan 5.1.0 BUILD.mk."""

_ZLIB_AARCH64_FLAGS = [
    "-DADLER32_SIMD_NEON",
    "-DCRC32_ARMV8_CRC32",
    "-DDEFLATE_SLIDE_HASH_NEON",
    "-DINFLATE_CHUNK_SIMD_NEON",
    "-DINFLATE_CHUNK_READ_64LE",
]

_ZLIB_X86_64_FLAGS = [
    "-DADLER32_SIMD_SSSE3",
    "-DCRC32_SIMD_SSE42_PCLMUL",
    "-DCRC32_SIMD_AVX512_PCLMUL",
    "-DDEFLATE_SLIDE_HASH_SSE2",
    "-DINFLATE_CHUNK_SIMD_SSE2",
    "-DINFLATE_CHUNK_READ_64LE",
]

_ZLIB_NEON_FLAGS = ["-O3", "-DBUILD_NEON", "-march=armv8-a+aes+crc"]

DEFLATE_COPTS = {
    "@platforms//cpu:aarch64": _ZLIB_AARCH64_FLAGS + _ZLIB_NEON_FLAGS,
    "@platforms//cpu:x86_64": _ZLIB_X86_64_FLAGS,
}

_GENERAL_REGS_ONLY_FLAGS = [
    "-D__MGENERAL_REGS_ONLY__",
    "-mgeneral-regs-only",
    "-ffreestanding",
    "-fwrapv",
]

_LIBUNWIND_FLAGS = [
    "-fexceptions",
    "-D_LIBUNWIND_USE_DLADDR=0",
    "-D_LIBUNWIND_IS_BAREMETAL=1",
]

_TINYMATH_FLAGS = [
    "-fmath-errno",
    "-fsigned-zeros",
    "-ftrapping-math",
    "-frounding-math",
    "-fno-reciprocal-math",
    "-fno-associative-math",
    "-fno-finite-math-only",
    "-fno-cx-limited-range",
]

_SHARED_NEXGEN32E_ASM = [
    "libc/nexgen32e/checkstackalign.S",
    "libc/nexgen32e/kcp437.S",
    "libc/nexgen32e/khalfcache3.S",
    "libc/nexgen32e/ksha256.S",
    "libc/nexgen32e/ksha512.S",
    "libc/nexgen32e/ktensindex.S",
    "libc/nexgen32e/longjmp.S",
    "libc/nexgen32e/mcount.S",
    "libc/nexgen32e/setjmp.S",
    "libc/nexgen32e/zip.S",
]

_X86_64_INTRIN_ASM = [
    "libc/intrin/getcpuidbrand.S",
    "libc/intrin/interrupts.S",
    "libc/intrin/kpollnames.S",
    "libc/intrin/leaky.S",
    "libc/intrin/maps_init.S",
    "libc/intrin/nocolor_init.S",
    "libc/intrin/pagesize_init.S",
    "libc/intrin/restore.S",
    "libc/intrin/sys_set_tls.S",
]

def _assembly_sources(cpu):
    exclude = [
        "libc/crt/**",
        "libc/sysv/errfuns/*.S",
        "libc/nt/API-MS-Win-Core-Memory-l1-1-6/**",
        "libc/testlib/**",
    ]
    if cpu == "aarch64":
        # The Clang port defines systemfive in libc/sysv/systemfive.S.
        # Omit the other files that BUILD.mk replaces with libc/empty.s.
        exclude += _X86_64_INTRIN_ASM + [
            "libc/calls/*.S",
            "libc/irq/*.S",
            "libc/log/*.S",
            "libc/nexgen32e/*.S",
            "libc/proc/vforkjmp.S",
            "libc/runtime/*.S",
            "libc/vga/*.S",
            "third_party/compiler_rt/nexgen32e/*.S",
        ]
        extra = _SHARED_NEXGEN32E_ASM + [
            "libc/runtime/clone-linux.S",
            "libc/runtime/ftrace-hook.S",
            "libc/runtime/init.S",
            "libc/runtime/sigsetjmp.S",
            "libc/runtime/zipos.S",
        ]
    else:
        exclude += [
            "libc/intrin/aarch64/**",
            "third_party/compiler_rt/sme-abi.S",
        ]
        extra = []
    return native.glob([
        "libc/**/*.S",
        "third_party/compiler_rt/**/*.S",
        "third_party/libunwind/*.S",
        "third_party/openmp/util2.S",
    ], exclude = exclude) + extra

def _zlib_groups(cpu):
    if cpu == "aarch64":
        base = _ZLIB_AARCH64_FLAGS
        variants = [
            (_ZLIB_NEON_FLAGS, [
                "third_party/zlib/crc32_simd_neon.c",
                "third_party/zlib/deflate.c",
            ]),
        ]
    else:
        base = _ZLIB_X86_64_FLAGS
        variants = [
            (["-O3", "-mpclmul", "-mavx512f", "-mvpclmulqdq", "-UCRC32_SIMD_SSE42_PCLMUL", "-DBUILD_AVX512"], [
                "third_party/zlib/crc32_simd_avx512.c",
            ]),
            (["-O3", "-msse4.2", "-mpclmul", "-UCRC32_SIMD_AVX512_PCLMUL", "-DBUILD_SSE42"], [
                "third_party/zlib/crc32_simd_sse42.c",
                "third_party/zlib/crc_folding.c",
            ]),
            (["-O3", "-mssse3"], ["third_party/zlib/adler32_simd.c"]),
        ]
    base = base + ["-std=gnu17"]
    return [(base, ["third_party/zlib/*.c"])] + [
        (base + flags, srcs)
        for flags, srcs in variants
    ]

def libcxx_sources():
    flags = [
        "-fexceptions",
        "-frtti",
        "-DLIBCXX_BUILDING_LIBCXXABI",
        "-D_LIBCPP_BUILDING_LIBRARY",
    ]

    # Preserve libcxx/BUILD.mk's member order across the locale.cpp override.
    errc = ["third_party/libcxx/errc.cpp"]
    sources = native.glob(["third_party/libcxx/*.cpp"], exclude = errc) + native.glob([
        "third_party/libcxx/fs/*.cpp",
        "third_party/libcxx/ryu/*.cpp",
    ]) + errc
    locale = sources.index("third_party/libcxx/locale.cpp")
    return [
        (flags, sources[:locale]),
        (flags + ["-O", "-g0"], [sources[locale]]),
        (flags, sources[locale + 1:]),
    ]

def _compile_groups(cpu):
    """Pairs of compile flags and file patterns. The last match wins."""
    arm = cpu == "aarch64"
    old_code = ["-fno-strict-aliasing", "-fno-strict-overflow"]
    syscall = ["-ffreestanding", "-mgeneral-regs-only"]
    tail_calls = ["-foptimize-sibling-calls"]
    crc32c = ["-march=armv8.1-a+crc+aes"] if arm else ["-msse4.1", "-mcrc32", "-mpclmul"]
    return [
        ([], [
            "dsp/audio/*.c",
            "libc/**/*.c",
            "libc/**/*.cc",
            "net/http/*.c",
            "third_party/double-conversion/*.cc",
            "third_party/double-conversion/dubble.c",
            "third_party/gdtoa/*.c",
            "third_party/getopt/*.c",
            "third_party/musl/*.c",
            "third_party/regex/regerror.c",
            "third_party/sed/*.c",
            "third_party/tz/*.c",
            "tool/args/*.c",
        ]),
        (old_code, ["third_party/regex/regcomp.c", "third_party/regex/regexec.c", "third_party/regex/tre-mem.c"]),
        (old_code + ["-DCRT_HAS_128BIT"], ["third_party/compiler_rt/**/*.c"]),
        (["-ffreestanding", "-fwrapv"], ["libc/nexgen32e/*.c"]),
        (["-fexceptions", "-frtti", "-D_LIBCXXABI_BUILDING_LIBRARY", "-D_LIBCPP_BUILDING_LIBRARY", "-DHAVE___CXA_THREAD_ATEXIT_IMPL"], [
            "third_party/libcxxabi/*.cc",
        ]),
        (["-fexceptions"], ["ctl/*.cc", "libc/mem/*.c"]),
        (tail_calls + ["-fexceptions"], [
            "libc/mem/_gc_free.c",
            "libc/mem/aligned_alloc.c",
            "libc/mem/free.c",
            "libc/mem/malloc.c",
            "libc/mem/malloc_usable_size.c",
            "libc/mem/memalign.c",
            "libc/mem/pvalloc.c",
            "libc/mem/realloc.c",
            "libc/mem/realloc_in_place.c",
            "libc/mem/valloc.c",
        ]),
        (tail_calls + ["-fexceptions", "-ffreestanding"], ["libc/mem/calloc.c"]),
        (_LIBUNWIND_FLAGS, ["third_party/libunwind/*.c"]),
        (_LIBUNWIND_FLAGS + ["-fno-rtti"], ["third_party/libunwind/libunwind.cc"]),
        # tr and zlib use K&R function definitions.
        (["-std=gnu17"], ["third_party/tr/*.c", "third_party/zlib/gz/*.c"]),
        (["-ffreestanding"], [
            "libc/calls/mkunixpath.c",
            "libc/intrin/ffs.c",
            "libc/intrin/memset.c",
            "libc/intrin/strcmp.c",
            "libc/intrin/strlen.c",
            "third_party/nsync/mem/*.c",
            "third_party/puff/puff.c",
            "third_party/xed/*.c",
        ] + (["libc/calls/getloadavg-nt.c"] if arm else [])),
        (["-ffreestanding", "-O"], ["third_party/nsync/*.c"]),
        (["-ffreestanding", "-O3"], [
            "libc/calls/sigenter-freebsd.c",
            "libc/calls/sigenter-netbsd.c",
            "libc/calls/sigenter-openbsd.c",
            "libc/calls/sigenter-xnu.c",
            "libc/calls/siginfo2cosmo.c",
            "libc/calls/termios2host.c",
        ]),
        (tail_calls + ["-ffreestanding"], ["third_party/dlmalloc/dlmalloc_abort.c"]),
        (tail_calls + ["-ffreestanding", "-O3"], ["third_party/dlmalloc/dlmalloc.c"]),
        (["-ffreestanding", "-fPIC", "-Os"], ["libc/calls/pledge-linux.c"]),
        (syscall, [
            "libc/sysv/enosys.c",
            "libc/sysv/errfun.c",
            "libc/sysv/errloc.c",
            "libc/sysv/linret.c",
            "libc/sysv/sysret.c",
        ]),
        (syscall + (tail_calls + ["-Os", "-fomit-frame-pointer"] if arm else []), ["libc/sysv/sysv.c"]),
        (["-ffreestanding", "-fno-jump-tables", "-Os"], ["libc/intrin/x86.c"]),
        (["-ffreestanding", "-fpie"], ["libc/intrin/memmove.c"]),
        (["-fpie"], [
            "libc/intrin/bzero.c",
            "libc/intrin/memcmp.c",
            "libc/stdio/vcscanf.c",
        ]),
        (["-fpie", "-Os"], [
            "libc/intrin/strerdoc.c",
            "libc/intrin/strerrno.c",
            "libc/sysv/errno-freebsd.c",
            "libc/sysv/errno-netbsd.c",
            "libc/sysv/errno-openbsd.c",
            "libc/sysv/errno-windows.c",
            "libc/sysv/errno-xnu.c",
            "libc/sysv/errno.c",
        ]),
        (["-O0"], ["libc/runtime/cosmo2.c"]),
        (["-O3"], [
            "libc/stdio/fputc.c",
            "libc/str/dosdatetimetounix.c",
            "libc/str/iso8601*.c",
            "libc/str/memset16.c",
            "libc/str/wmemset.c",
            "net/http/formathttpdatetime.c",
        ]),
        (["-Os"], [
            "libc/str/getzipcdircomment*.c",
            "libc/str/getzipcdiroffset.c",
            "libc/str/getzipcdirrecords.c",
            "libc/str/getzipcfile*.c",
            "libc/str/getzipeocd.c",
            "libc/str/getziplfile*.c",
            "net/http/categorizeip.c",
            "net/http/gethttpheadername.c",
            "net/http/getipcategoryname.c",
            "net/http/is*ip.c",
        ]),
        (_TINYMATH_FLAGS, ["libc/tinymath/*.c"]),
        (_TINYMATH_FLAGS + ["-fno-builtin"], ["libc/tinymath/lround*.c"]),
        (["-fno-jump-tables"], ["libc/fmt/*.c"]),
        (tail_calls + ["-fno-jump-tables"], ["libc/fmt/zleb64.c"]),
        (["-fno-jump-tables", "-O3"], ["libc/fmt/formatint64thousands.c"]),
        (["-fno-jump-tables", "-Os"], ["libc/fmt/atoi.c", "libc/fmt/wcstol.c", "libc/fmt/wcstoul.c"]),
        (["-mgeneral-regs-only"], ["libc/log/checkfail.c"]),
        (_GENERAL_REGS_ONLY_FLAGS, ["libc/**/*.greg.c"]),
        (_GENERAL_REGS_ONLY_FLAGS + ["-O3"], ["third_party/xed/x86ild.greg.c"]),
        (_GENERAL_REGS_ONLY_FLAGS + ["-Os"], ["libc/intrin/mman.greg.c"]),
        (_GENERAL_REGS_ONLY_FLAGS + ["-fno-jump-tables"], [
            "libc/fmt/itoa64fixed16.greg.c",
            "libc/fmt/itoa64radix16.greg.c",
        ]),
        (crc32c, ["libc/str/crc32c.cc"]),
        (["-mcmodel=large"] if arm else [], ["libc/calls/sigaction.c", "libc/runtime/enable_tls.c"]),
    ] + _zlib_groups(cpu)

def openmp_cxx_sources():
    return [(["-fno-strict-aliasing"], native.glob(["third_party/openmp/*.cpp"]))]

def libcosmo_sources(only = None):
    """Groups sources that follow OpenMP and libc++ in libcosmo.a.

    Args:
        only: Optional dictionary of source filenames to rebuild per CPU.

    Returns:
        A list of (compiler options, sources) pairs in archive order.
    """
    cpus = ["aarch64", "x86_64"]
    grouped = {}
    intrin = {}
    for cpu in cpus:
        options = {src: () for src in _assembly_sources(cpu)}
        for flags, patterns in _compile_groups(cpu):
            flags = tuple(flags)
            for src in native.glob(patterns, exclude = [
                # threaded.c only defines __tls_index on AArch64.
                # hostos.S already defines __tls_index on both CPUs.
                "libc/nexgen32e/threaded.c",
                "libc/testlib/**",
                "third_party/sed/cmd.c",
                "third_party/tr/cmd.c",
            ]):
                options[src] = flags

        if only:
            options = {src: options[src] for src in only[cpu]}

        platform = "@platforms//cpu:" + cpu
        for src, flags in options.items():
            groups = intrin if src.startswith("libc/intrin/") else grouped
            if flags not in groups:
                groups[flags] = {"@platforms//cpu:" + arch: [] for arch in cpus}
            groups[flags][platform].append(src)

    # BFD resolves __gxx_personality_v0 from libcxxabi before libc/intrin.
    errfuns = [] if only else [([], native.glob(["libc/sysv/errfuns/*.S"]))]
    return [
        (list(flags), select(srcs))
        for groups in [grouped, intrin]
        for flags, srcs in groups.items()
    ] + errfuns

SDK_TOOL_SRCS = {
    "apelink": [
        "third_party/haclstar/blake2b.c",
        "third_party/haclstar/notice.c",
        "tool/build/lib/parsesupportvector.c",
    ],
    "fixupobj": [],
    "objbincopy": [],
    "pecheck": [],
    "tlscc": [],
    "zipobj": [
        "tool/build/lib/elfwriter.c",
        "tool/build/lib/elfwriter_cargoculting.c",
        "tool/build/lib/elfwriter_yoink.c",
        "tool/build/lib/elfwriter_zip.c",
        "tool/build/lib/interner.c",
        "tool/build/lib/stripcomponents.c",
    ],
}
