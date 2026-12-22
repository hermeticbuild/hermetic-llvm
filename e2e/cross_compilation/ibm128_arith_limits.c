#include <float.h>
#include <math.h>
#include <stdio.h>

// Clang lowers __ibm128 arithmetic to compiler-rt's __gcc_qadd, __gcc_qsub,
// __gcc_qmul and __gcc_qdiv. Near DBL_MAX, some of their intermediates can
// overflow even though the result is finite, and an overflowing result must
// be an infinity whose low double is zero. Near the smallest doubles, some
// of their intermediates can underflow even though the result is not tiny.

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

    // Results within 2^-1074 of the overflow threshold, DBL_MAX + 2^970,
    // which only an exact comparison tells apart from it.
    volatile __ibm128 n = make(0x1p+1023, -0x1p-1074);
    check_exact("n + b", n + b, DBL_MAX, 0x1.fffffffffffffp+969);
    volatile __ibm128 r = make(1.5, -0x1p-1074), s = make(0x1.5555555555555p+1023, 0);
    check_exact("r * s", r * s, DBL_MAX, 0x1.fffffffffffffp+969);
    check_exact("s * r", s * r, DBL_MAX, 0x1.fffffffffffffp+969);

    // Overflowing results whose high doubles do not overflow.
    volatile __ibm128 g = make(DBL_MAX, 0x1.fffffffffffffp+969);
    volatile __ibm128 h = make(1, 0x1p-60), k = make(1, -0x1p-60);
    check_exact("g * h", g * h, INFINITY, 0);
    check_exact("g / k", g / k, INFINITY, 0);
    check_exact("-g / k", -g / k, -INFINITY, 0);
    check_exact("g + b", g + b, INFINITY, 0);

    // Tiny operands whose results are not tiny.
    volatile __ibm128 t = make(0x1.d158p-1057, 0), u = make(-0x1.336bea4711ap-1029, 0);
    check_exact("t / u", t / u, -0x1.8381cabc7eefdp-28, -0x1.21e1378892202p-82);
    volatile __ibm128 v = make(-0x1.6974f7da581d1p-8, -0x1.d4f9bf14521a8p-64),
                      w = make(0x1.c1902f8304aedp-990, -0x1.fa1c3948p-1045);
    check_exact("v * w", v * w, -0x1.3d60ddcb6b2a9p-997, 0x1.bf527cp-1052);

    // The reproducer from review: a quotient by a tiny divisor at the overflow
    // threshold, and its finite neighbor.
    volatile __ibm128 four = 4, two = 2, tiny = DBL_MIN;
    check_exact("four / tiny", four / tiny, INFINITY, 0);
    check_exact("two / tiny", two / tiny, 0x1p+1023, 0);

    // Exact results just above 2^1023 with subnormal low doubles, which must
    // not change when the overflow handling halves the operands.
    volatile __ibm128 one = 1, hm = make(0x1p+1023, 0x1p-1074),
                      hn = make(0x1.8p+1023, -0x1p-1074), hd = make(0x1.8p+1023, 0x1.8p-1073);
    check_exact("hm * one", hm * one, 0x1p+1023, 0x1p-1074);
    check_exact("hn * one", hn * one, 0x1.8p+1023, -0x1p-1074);
    check_exact("hd / one", hd / one, 0x1.8p+1023, 0x1.8p-1073);

    // Quotients far above the overflow threshold, whose exact overflow check
    // must not overflow itself.
    volatile __ibm128 den = 0.6, den2 = 0.89;
    check_exact("x / den", x / den, INFINITY, 0);
    check_exact("-x / den2", -x / den2, -INFINITY, 0);

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
