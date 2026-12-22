#include <stdio.h>
#include <string.h>

// An __ibm128 argument arrives as its two doubles, and SelectionDAG builds it
// from them with the low-order double as the first operand. On little-endian
// targets the high-order double is in the low 64 bits of its integer view, but
// SelectionDAG's demanded bits analysis took the first operand for the low 64
// bits, so when only one of the doubles of an __ibm128 argument was read, it
// kept the other one and replaced the one read with an undefined value.
//
// Its demanded bits analysis of copysign also took the sign bit of an
// __ibm128 for the most significant bit of its integer view, which on
// little-endian targets is the sign of the low-order double. So it dropped a
// copysign of which only the high-order double was read.
//
// Each check is a function of its own and takes its __ibm128 by value.

#define NOINLINE __attribute__((noinline))

static NOINLINE unsigned long long high_double(__ibm128 x) {
    unsigned long long v;
    memcpy(&v, &x, sizeof v);
    return v;
}

static NOINLINE unsigned long long low_double(__ibm128 x) {
    unsigned long long v;
    memcpy(&v, (const char *)&x + 8, sizeof v);
    return v;
}

// __builtin_copysignl would convert to long double, which is double on musl.
static NOINLINE unsigned long long high_double_of_copysign(__ibm128 x, __ibm128 y) {
    const __ibm128 c = __builtin_elementwise_copysign(x, y);
    unsigned long long v;
    memcpy(&v, &c, sizeof v);
    return v;
}

static NOINLINE unsigned long long low_double_of_copysign(__ibm128 x, __ibm128 y) {
    const __ibm128 c = __builtin_elementwise_copysign(x, y);
    unsigned long long v;
    memcpy(&v, (const char *)&c + 8, sizeof v);
    return v;
}

static NOINLINE double copysign_of_double(double x, __ibm128 y) {
    return __builtin_copysign(x, (double)y);
}

static unsigned long long bits_of(double d) {
    unsigned long long v;
    memcpy(&v, &d, sizeof v);
    return v;
}

static int check(const char *what, unsigned long long got, unsigned long long want) {
    if (got != want) {
        printf("%s = %016llx, want %016llx\n", what, got, want);
        return 1;
    }
    return 0;
}

int main(void) {
    int failures = 0;

    // x = 1 + 2^-60 = (1, 2^-60).
    volatile double x_hi = 1.0, x_lo = 0x1p-60;
    const double x_parts[2] = {x_hi, x_lo};
    __ibm128 x;
    memcpy(&x, x_parts, sizeof x);

    failures += check("high double of x", high_double(x), bits_of(1.0));
    failures += check("low double of x", low_double(x), bits_of(0x1p-60));

    // y = -1 + 2^-60 = (-1, 2^-60), whose low-order double is positive.
    volatile double y_hi = -1.0, y_lo = 0x1p-60;
    const double y_parts[2] = {y_hi, y_lo};
    __ibm128 y;
    memcpy(&y, y_parts, sizeof y);

    // copysign(x, y) = -x = (-1, -2^-60).
    failures += check("high double of copysign(x, y)", high_double_of_copysign(x, y),
                      bits_of(-1.0));
    failures += check("low double of copysign(x, y)", low_double_of_copysign(x, y),
                      bits_of(-0x1p-60));
    failures += check("copysign(2, y)", bits_of(copysign_of_double(2.0, y)), bits_of(-2.0));

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
