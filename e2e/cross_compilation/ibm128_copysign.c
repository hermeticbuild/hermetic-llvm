#include <stdio.h>
#include <string.h>

// copysign of an __ibm128 copies the sign onto its high-order double and
// flips the sign of its low-order double if that flipped the high-order one.
// SelectionDAG lowered it to a call to copysignl, but long double is double on
// musl, so copysignl took the sign from the low-order double of x.

#define NOINLINE __attribute__((noinline))

typedef struct {
    double hi, lo;
} Pair;

NOINLINE Pair copysign_of(const __ibm128 *x, const __ibm128 *y) {
    return __builtin_bit_cast(Pair, __builtin_elementwise_copysign(*x, *y));
}

static unsigned long long bits_of(double d) {
    unsigned long long v;
    memcpy(&v, &d, sizeof v);
    return v;
}

static int check(const char *what, double got, double want) {
    if (bits_of(got) != bits_of(want)) {
        printf("%s = %a, want %a\n", what, got, want);
        return 1;
    }
    return 0;
}

int main(void) {
    int failures = 0;

    // x = 1 - 2^-60 = (1, -2^-60).
    volatile double x_hi = 1.0, x_lo = -0x1p-60;
    const double x_parts[2] = {x_hi, x_lo};
    __ibm128 x;
    memcpy(&x, x_parts, sizeof x);
    const __ibm128 two = 2, minus_two = -2;

    Pair p = copysign_of(&x, &two);
    failures += check("high double of copysign(x, 2)", p.hi, 1.0);
    failures += check("low double of copysign(x, 2)", p.lo, -0x1p-60);
    p = copysign_of(&x, &minus_two);
    failures += check("high double of copysign(x, -2)", p.hi, -1.0);
    failures += check("low double of copysign(x, -2)", p.lo, 0x1p-60);

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
