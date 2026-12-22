#include <stdio.h>

// Clang lowers converting an __int128 to __ibm128 to compiler-rt's
// __floattitf, which must be monotone.

typedef __int128 i128;

int main(void) {
    int failures = 0;

    // The reproducer from review: converting i + 1 produced a smaller value
    // than converting i.
    volatile i128 base = -((i128)1 << 117) - 1025;
    for (int k = -2048; k < 2048; ++k) {
        i128 i = base + k;
        __ibm128 lo = (__ibm128)i, hi = (__ibm128)(i + 1);
        if (!(lo < hi)) {
            union {
                __ibm128 ld;
                double d[2];
            } a = {.ld = lo}, b = {.ld = hi};
            if (failures < 10)
                printf("(__ibm128)(base + %d) = %a + %a, not below (__ibm128)(base + %d) = %a + %a\n",
                       k, a.d[0], a.d[1], k + 1, b.d[0], b.d[1]);
            failures++;
        }
    }

    // The reproducer from review: the conversion must be canonical, with the
    // high double the sum rounded to double, so that it equals the constant
    // that Clang folds for the same value.
    static const __ibm128 limit = (__ibm128)((((i128)1 << 54) + 1) * (((i128)1 << 54) + 1));
    volatile long long sample = (1LL << 54) + 1;
    const long long side = sample;
    union {
        __ibm128 ld;
        double d[2];
    } energy = {.ld = (__ibm128)((i128)side * side)}, folded = {.ld = limit};
    if (energy.d[0] != 0x1p+108 || energy.d[1] != 0x1p+55 || energy.ld != limit) {
        printf("(__ibm128)((2^54 + 1)^2) = (%a, %a), want (0x1p+108, 0x1p+55); folded (%a, %a)\n",
               energy.d[0], energy.d[1], folded.d[0], folded.d[1]);
        failures++;
    }

    // The reproducer from review: Clang must fold the conversion of a value
    // with more than 106 significant bits to the same pair as __floattitf,
    // rather than rounding it to 106 bits first.
    static const __ibm128 square = (__ibm128)((i128)10000000000000001LL * 10000000000000001LL);
    volatile long long root = 10000000000000001LL;
    const long long edge = root;
    union {
        __ibm128 ld;
        double d[2];
    } runtime = {.ld = (__ibm128)((i128)edge * edge)}, constant = {.ld = square};
    if (runtime.d[0] != 0x1.3b8b5b5056e18p+106 || runtime.d[1] != -0x1.8053440fbfffep+51 ||
        constant.d[0] != runtime.d[0] || constant.d[1] != runtime.d[1]) {
        printf("(__ibm128)(10000000000000001^2) = (%a, %a), want (0x1.3b8b5b5056e18p+106, "
               "-0x1.8053440fbfffep+51); folded (%a, %a)\n",
               runtime.d[0], runtime.d[1], constant.d[0], constant.d[1]);
        failures++;
    }

    // The reproducer from review: Clang must also fold the conversion of that
    // pair back to __int128 exactly, as __fixtfti does at run time.
    volatile __ibm128 copy = square;
    const i128 exact = (i128)10000000000000001LL * 10000000000000001LL;
    const i128 folded_back = (i128)square, runtime_back = (i128)copy;
    if (folded_back != exact || runtime_back != exact) {
        printf("(__int128)(__ibm128)(10000000000000001^2) - 10000000000000001^2 = %lld folded, %lld at run "
               "time, want 0\n",
               (long long)(folded_back - exact), (long long)(runtime_back - exact));
        failures++;
    }

    // The reproducers from review: Clang must fold the conversion of (2^54, -1)
    // to unsigned long long, whose low double is negative, and of (-2^63, 1)
    // to long long, whose sign bit comes from the high double, to the sum of
    // the doubles, as __fixunstfdi and __fixtfdi do at run time.
    static const unsigned long long folded_u = (unsigned long long)(__ibm128)((1ULL << 54) - 1);
    static const long long folded_s = (long long)(__ibm128)(-9223372036854775807LL);
    volatile unsigned long long u = (1ULL << 54) - 1;
    volatile long long s = -9223372036854775807LL;
    const unsigned long long runtime_u = (unsigned long long)(__ibm128)u;
    const long long runtime_s = (long long)(__ibm128)s;
    if (folded_u != u || runtime_u != u || folded_s != s || runtime_s != s) {
        printf("(unsigned long long)(__ibm128)(2^54 - 1) = %llx folded, %llx at run time; "
               "(long long)(__ibm128)(-2^63 + 1) = %llx folded, %llx at run time\n",
               folded_u, runtime_u, (unsigned long long)folded_s, (unsigned long long)runtime_s);
        failures++;
    }

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
