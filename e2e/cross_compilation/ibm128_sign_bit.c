#include <stdio.h>
#include <string.h>

// An __ibm128 has two sign bits, those of its two doubles: on little-endian
// targets the high-order double is the low 64 bits of its integer view, and on
// big-endian targets the most significant bit is the sign of the high-order
// double only. LLVM's APFloat said that the sign bit of ppc_fp128 is the most
// significant bit, so code that relies on that miscompiled it.
//
// fabs and negation change the signs of both doubles. When the loop vectorizer
// made <2 x ppc_fp128> operations of them, SelectionDAG kept only the most
// significant bit of each element, so the vectorized iterations kept the sign
// of the high-order double on little-endian targets and that of the low-order
// double on big-endian targets. With three elements, the last one is done by
// the scalar remainder.
//
// InstCombine demanded only the most significant bit of the sign operand of a
// copysign, so it folded a copysign from a zero-extended 64-bit integer, whose
// low 64 bits are the high-order double on little-endian targets, to a
// positive one.

#define NOINLINE __attribute__((noinline))
#define N 3

typedef struct {
    double hi, lo;
} Pair;

NOINLINE void high_of_fabs(double *restrict out, const __ibm128 *restrict x, int n) {
#pragma clang loop vectorize_width(2) interleave_count(1)
    for (int i = 0; i < n; ++i)
        out[i] = __builtin_bit_cast(Pair, __builtin_elementwise_abs(x[i])).hi;
}

NOINLINE void low_of_fabs(double *restrict out, const __ibm128 *restrict x, int n) {
#pragma clang loop vectorize_width(2) interleave_count(1)
    for (int i = 0; i < n; ++i)
        out[i] = __builtin_bit_cast(Pair, __builtin_elementwise_abs(x[i])).lo;
}

NOINLINE void high_of_neg(double *restrict out, const __ibm128 *restrict x, int n) {
#pragma clang loop vectorize_width(2) interleave_count(1)
    for (int i = 0; i < n; ++i)
        out[i] = __builtin_bit_cast(Pair, -x[i]).hi;
}

NOINLINE void low_of_neg(double *restrict out, const __ibm128 *restrict x, int n) {
#pragma clang loop vectorize_width(2) interleave_count(1)
    for (int i = 0; i < n; ++i)
        out[i] = __builtin_bit_cast(Pair, -x[i]).lo;
}

NOINLINE double high_of_copysign_two_from(unsigned long long h) {
    return __builtin_bit_cast(
               Pair, __builtin_elementwise_copysign(
                         (__ibm128)2, __builtin_bit_cast(__ibm128, (unsigned __int128)h)))
        .hi;
}

static unsigned long long bits_of(double d) {
    unsigned long long v;
    memcpy(&v, &d, sizeof v);
    return v;
}

static int check_all(const char *what, const double *got, double want) {
    int failures = 0;
    for (int i = 0; i < N; ++i) {
        if (bits_of(got[i]) != bits_of(want)) {
            printf("%s[%d] = %a, want %a\n", what, i, got[i], want);
            failures = 1;
        }
    }
    return failures;
}

int main(void) {
    int failures = 0;

    // x = -1 + 2^-60 = (-1, 2^-60), so |x| = -x = (1, -2^-60).
    volatile double x_hi = -1.0, x_lo = 0x1p-60;
    const double x_parts[2] = {x_hi, x_lo};
    __ibm128 x[N];
    for (int i = 0; i < N; ++i)
        memcpy(&x[i], x_parts, sizeof x[i]);

    // Keep the trip count unknown, so that the loops are vectorized.
    volatile int n = N;
    double out[N];
    high_of_fabs(out, x, n);
    failures += check_all("high double of fabs(x)", out, 1.0);
    low_of_fabs(out, x, n);
    failures += check_all("low double of fabs(x)", out, -0x1p-60);
    high_of_neg(out, x, n);
    failures += check_all("high double of -x", out, 1.0);
    low_of_neg(out, x, n);
    failures += check_all("low double of -x", out, -0x1p-60);

    // h is the high-order double on little-endian targets and the low-order
    // double, under a high-order +0, on big-endian targets.
    volatile unsigned long long minus_one = bits_of(-1.0);
    const double got = high_of_copysign_two_from(minus_one);
    const double want = __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__ ? -2.0 : 2.0;
    if (bits_of(got) != bits_of(want)) {
        printf("copysign(2, h) = %a, want %a\n", got, want);
        failures += 1;
    }

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
