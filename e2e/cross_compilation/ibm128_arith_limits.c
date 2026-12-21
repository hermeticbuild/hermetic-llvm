#include <float.h>
#include <math.h>
#include <stdio.h>

// Clang lowers __ibm128 arithmetic to compiler-rt's __gcc_qadd, __gcc_qsub,
// __gcc_qmul and __gcc_qdiv. Near DBL_MAX, some of their intermediates can
// overflow even though the result is finite, and an overflowing result must
// be an infinity whose low double is zero.

typedef union {
    __ibm128 ld;
    double d[2];
} dd;

static __ibm128 make(double hi, double lo) {
    dd u = {.d = {hi, lo}};
    return u.ld;
}

static int failures;

static void check_near(const char *expr, __ibm128 got, double want, double tolerance) {
    dd u = {.ld = got};
    double hi = u.d[0], lo = u.d[1];
    if (!isfinite(hi) || !isfinite(lo) || !(fabs((hi - want) + lo) <= tolerance)) {
        printf("%s = %a + %a, want %a\n", expr, hi, lo, want);
        failures++;
    }
}

static void check_exact(const char *expr, __ibm128 got, double want_hi, double want_lo) {
    dd u = {.ld = got};
    if (u.d[0] != want_hi || u.d[1] != want_lo) {
        printf("%s = (%a, %a), want (%a, %a)\n", expr, u.d[0], u.d[1], want_hi, want_lo);
        failures++;
    }
}

int main(void) {
    // The reproducers from review.
    volatile __ibm128 x = DBL_MAX, y = DBL_MAX / 9;
    double yd = DBL_MAX / 9;

    check_near("(x - y) - x", (x - y) - x, -yd, yd * 0x1p-100);
    check_near("(x - y) + -x", (x - y) + -x, -yd, yd * 0x1p-100);
    check_near("x / y", x / y, 9, 0x1p-40);
    check_near("-x / y", -x / y, -9, 0x1p-40);

    // Finite results whose high doubles overflow.
    volatile __ibm128 a = make(0x1p+1023, -0x1p+968), b = make(0x1.fffffffffffffp+1022, 0);
    check_exact("a + b", a + b, DBL_MAX, 0x1.8p+969);
    check_exact("a - -b", a - -b, DBL_MAX, 0x1.8p+969);
    volatile __ibm128 c = make(0x1p+512, -0x1p+458), d = make(0x1p+512, -0x1p+457);
    check_exact("c * d", c * d, DBL_MAX, 0x1p+969);
    volatile __ibm128 e = make(DBL_MAX, -0x1.fffffffffffffp+968),
                      f = make(0x1.fffffffffffffp-1, 0x1.fffffffffffffp-55);
    check_exact("e / f", e / f, DBL_MAX, 0x1p+969);

    // Results at or just above the largest double-double, whose computed
    // high doubles overflow.
    volatile __ibm128 m = make(0x1p+1023, -0x1p+917);
    check_exact("m + b", m + b, DBL_MAX, 0x1.fffffffffffffp+969);
    check_exact("-m - b", -m - b, -DBL_MAX, -0x1.fffffffffffffp+969);
    volatile __ibm128 big = make(DBL_MAX, 0x1.fffffffffffffp+969);
    volatile __ibm128 p = make(1, 0x1p-107), q = make(1, -0x1p-107);
    check_exact("big * p", big * p, DBL_MAX, 0x1.fffffffffffffp+969);
    check_exact("-big / q", -big / q, -DBL_MAX, -0x1.fffffffffffffp+969);

    // Overflowing results whose high doubles do not overflow.
    volatile __ibm128 g = make(DBL_MAX, 0x1.fffffffffffffp+969);
    volatile __ibm128 h = make(1, 0x1p-60), k = make(1, -0x1p-60);
    check_exact("g * h", g * h, INFINITY, 0);
    check_exact("g / k", g / k, INFINITY, 0);
    check_exact("-g / k", -g / k, -INFINITY, 0);
    check_exact("g + b", g + b, INFINITY, 0);

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
