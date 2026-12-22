#include <fenv.h>
#include <math.h>
#include <stdio.h>

// fabs of an __ibm128 is a bit operation: it raises no floating-point
// exception, and negates the low-order double only if the high-order one is
// negative. SelectionDAG used to compare the high-order double with its
// absolute value instead. That raises an invalid operation exception on a
// signaling NaN, and is false for every NaN, so the low-order double of a
// positive NaN was negated too.

#define NOINLINE __attribute__((noinline))

typedef union {
    __ibm128 ld;
    double d[2];
} dd;

NOINLINE void store_fabs(__ibm128 *out, const __ibm128 *x) {
    *out = __builtin_elementwise_abs(*x);
}

static int check(const char *what, double hi, double lo, int want_lo_negative) {
    const volatile dd x = {.d = {hi, lo}};
    dd in, out;
    in.ld = x.ld;
    feclearexcept(FE_ALL_EXCEPT);
    store_fabs(&out.ld, &in.ld);
    const int invalid = fetestexcept(FE_INVALID) != 0;
    const int hi_negative = signbit(out.d[0]) != 0;
    const int lo_negative = signbit(out.d[1]) != 0;
    if (invalid || hi_negative || lo_negative != want_lo_negative) {
        printf("fabs(%s): FE_INVALID %d, want 0; signs (%d, %d), want (0, %d)\n", what, invalid,
               hi_negative, lo_negative, want_lo_negative);
        return 1;
    }
    return 0;
}

int main(void) {
    int failures = 0;

    failures += check("(sNaN, 0)", __builtin_nans(""), 0.0, 0);
    failures += check("(NaN, 1)", __builtin_nan(""), 1.0, 0);
    failures += check("(-NaN, 1)", -__builtin_nan(""), 1.0, 1);

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
