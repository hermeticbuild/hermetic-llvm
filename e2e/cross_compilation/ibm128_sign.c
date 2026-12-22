#include <stdio.h>
#include <string.h>

// fabs and negation of an __ibm128 change the signs of both of its doubles,
// and its sign is that of the high-order double, which is at the lower
// address: in the low 64 bits of its integer view on little-endian targets
// and in the high 64 bits on big-endian targets. SelectionDAG used to assume
// that the sign bit of a ppc_fp128 is the most significant bit of its integer
// view and that fabs and negation change nothing else, so at -O2 it dropped a
// fabs or a negation of which only the high-order double was read on
// little-endian targets, and folded the most significant bit of a fabs to 0.
//
// Each check is a function of its own, so that its pattern is in one basic
// block, and takes a pointer, so that the value comes from memory.

#define NOINLINE __attribute__((noinline))

static NOINLINE unsigned long long high_double_of_fabs(const __ibm128 *p) {
    const __ibm128 a = __builtin_elementwise_abs(*p);
    unsigned long long v;
    memcpy(&v, &a, sizeof v);
    return v;
}

static NOINLINE unsigned long long low_double_of_fabs(const __ibm128 *p) {
    const __ibm128 a = __builtin_elementwise_abs(*p);
    unsigned long long v;
    memcpy(&v, (const char *)&a + 8, sizeof v);
    return v;
}

static NOINLINE unsigned long long high_double_of_neg(const __ibm128 *p) {
    const __ibm128 a = -*p;
    unsigned long long v;
    memcpy(&v, &a, sizeof v);
    return v;
}

static NOINLINE unsigned long long low_double_of_neg(const __ibm128 *p) {
    const __ibm128 a = -*p;
    unsigned long long v;
    memcpy(&v, (const char *)&a + 8, sizeof v);
    return v;
}

static NOINLINE int msb_of_fabs(const __ibm128 *p) {
    const __ibm128 a = __builtin_elementwise_abs(*p);
    unsigned __int128 bits;
    memcpy(&bits, &a, sizeof bits);
    return (int)(bits >> 127);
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

    // x = -(1 - 2^-60) = (-1, 2^-60), so |x| = -x = (1, -2^-60).
    volatile double x_hi = -1.0, x_lo = 0x1p-60;
    const double x_parts[2] = {x_hi, x_lo};
    __ibm128 x;
    memcpy(&x, x_parts, sizeof x);

    failures += check("high double of fabs(x)", high_double_of_fabs(&x), bits_of(1.0));
    failures += check("low double of fabs(x)", low_double_of_fabs(&x), bits_of(-0x1p-60));
    failures += check("high double of -x", high_double_of_neg(&x), bits_of(1.0));
    failures += check("low double of -x", low_double_of_neg(&x), bits_of(-0x1p-60));
    // The most significant bit of the integer view of |x| is the sign of its
    // low-order double on little-endian targets.
    failures += check("most significant bit of fabs(x)", msb_of_fabs(&x),
                      __BYTE_ORDER__ == __ORDER_LITTLE_ENDIAN__);

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
