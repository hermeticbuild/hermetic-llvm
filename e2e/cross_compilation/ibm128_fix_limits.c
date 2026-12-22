#include <stdint.h>
#include <stdio.h>

// Converting __ibm128 to an integer lowers to these compiler-rt helpers. Near
// each range limit the high double is the first power of two past the range,
// and the sign of the low double decides whether the value is in range. When
// the low double is far below the high double, its mantissa shifts out
// entirely, and only its sign may change the result.

typedef __int128 i128;
typedef unsigned __int128 u128;

int64_t __fixtfdi(__ibm128);
uint64_t __fixunstfdi(__ibm128);
i128 __fixtfti(__ibm128);
u128 __fixunstfti(__ibm128);

#define I128_MAX ((i128)(~(u128)0 >> 1))
#define I128_MIN (-I128_MAX - 1)
#define U128_MAX (~(u128)0)

static __ibm128 dd(double hi, double lo) {
    union {
        __ibm128 ld;
        double d[2];
    } u = {.d = {hi, lo}};
    return u.ld;
}

static int failures;

static void check(const char *helper, double hi, double lo, u128 got, u128 want) {
    if (got != want) {
        printf("%s(%a + %a) = %016llx%016llx, want %016llx%016llx\n", helper, hi, lo,
               (unsigned long long)(got >> 64), (unsigned long long)got,
               (unsigned long long)(want >> 64), (unsigned long long)want);
        failures++;
    }
}

#define CHECK(helper, hi, lo, want) check(#helper, hi, lo, (u128)helper(dd(hi, lo)), (u128)(want))

int main(void) {
    // The reproducer from review: (long long)(__ibm128)(LLONG_MAX - 1).
    volatile __ibm128 x = (__ibm128)(INT64_MAX - 1);
    check("(long long)", 0x1p63, -2.0, (u128)(long long)x, (u128)(INT64_MAX - 1));

    // The reproducer from review: an average that converges to 1000000 from
    // above, leaving a low double of about 2^-120.
    volatile __ibm128 avg = 1000001;
    for (int i = 0; i < 120; ++i)
        avg = (avg + 1000000) * 0.5;
    check("(long long)", 1000000.0, 0x1p-120, (u128)(long long)avg, 1000000);
    check("(unsigned long long)", 1000000.0, 0x1p-120, (u128)(unsigned long long)avg, 1000000);

    CHECK(__fixtfdi, 1000000.0, 0x1p-119, 1000000);
    CHECK(__fixtfdi, 1000000.0, 0x1p-120, 1000000);
    CHECK(__fixtfdi, 1000000.0, -0x1p-119, 999999);
    CHECK(__fixtfdi, 1000000.0, -0x1p-120, 999999);
    CHECK(__fixtfdi, -1000000.0, 0x1p-119, -999999);
    CHECK(__fixtfdi, -1000000.0, 0x1p-120, -999999);
    CHECK(__fixtfdi, -1000000.0, -0x1p-119, -1000000);
    CHECK(__fixtfdi, -1000000.0, -0x1p-120, -1000000);
    CHECK(__fixtfdi, -0x1p63, 0x1p-120, INT64_MIN + 1);
    CHECK(__fixtfdi, -0x1p63, 0x1p-1074, INT64_MIN + 1);
    CHECK(__fixunstfdi, 1000000.0, 0x1p-120, 1000000);
    CHECK(__fixunstfdi, 1000000.0, 0x1p-121, 1000000);
    CHECK(__fixunstfdi, 1000000.0, -0x1p-120, 999999);
    CHECK(__fixunstfdi, 1000000.0, -0x1p-121, 999999);

    CHECK(__fixtfdi, 0x1p63, -0x1p-1074, INT64_MAX);
    CHECK(__fixtfdi, 0x1p63, -0.5, INT64_MAX);
    CHECK(__fixtfdi, 0x1p63, -1.0, INT64_MAX);
    CHECK(__fixtfdi, 0x1p63, -1.5, INT64_MAX - 1);
    CHECK(__fixtfdi, 0x1p63, -2.0, INT64_MAX - 1);
    CHECK(__fixtfdi, 0x1p63, -1024.0, INT64_MAX - 1023);
    CHECK(__fixtfdi, 0x1p63, 0.0, INT64_MAX);
    CHECK(__fixtfdi, 0x1p63, 1.0, INT64_MAX);
    CHECK(__fixtfdi, -0x1p63, 0.5, INT64_MIN + 1);
    CHECK(__fixtfdi, -0x1p63, 2.0, INT64_MIN + 2);
    CHECK(__fixtfdi, -0x1p63, 0.0, INT64_MIN);
    CHECK(__fixtfdi, -0x1p63, -1.0, INT64_MIN);

    CHECK(__fixunstfdi, 0x1p64, -0x1p-1074, UINT64_MAX);
    CHECK(__fixunstfdi, 0x1p64, -0.5, UINT64_MAX);
    CHECK(__fixunstfdi, 0x1p64, -1.0, UINT64_MAX);
    CHECK(__fixunstfdi, 0x1p64, -1.5, UINT64_MAX - 1);
    CHECK(__fixunstfdi, 0x1p64, -2.0, UINT64_MAX - 1);
    CHECK(__fixunstfdi, 0x1p64, -1024.0, UINT64_MAX - 1023);
    CHECK(__fixunstfdi, 0x1p64, 0.0, UINT64_MAX);
    CHECK(__fixunstfdi, 0x1p64, 1.0, UINT64_MAX);
    CHECK(__fixunstfdi, 1.0, -0x1p-60, 0);
    CHECK(__fixunstfdi, -1.0, 0.0, 0);

    CHECK(__fixtfti, 0x1p127, -0.5, I128_MAX);
    CHECK(__fixtfti, 0x1p127, -2.0, I128_MAX - 1);
    CHECK(__fixtfti, 0x1p127, -0x1p73, I128_MAX - (((i128)1 << 73) - 1));
    CHECK(__fixtfti, -0x1p127, 0.5, I128_MIN + 1);
    CHECK(__fixtfti, -0x1p127, 2.0, I128_MIN + 2);

    CHECK(__fixunstfti, 0x1p128, -0x1p-1074, U128_MAX);
    CHECK(__fixunstfti, 0x1p128, -0.5, U128_MAX);
    CHECK(__fixunstfti, 0x1p128, -1.0, U128_MAX);
    CHECK(__fixunstfti, 0x1p128, -1.5, U128_MAX - 1);
    CHECK(__fixunstfti, 0x1p128, -2.0, U128_MAX - 1);
    CHECK(__fixunstfti, 0x1p128, -0x1p74, U128_MAX - (((u128)1 << 74) - 1));
    CHECK(__fixunstfti, 0x1p128, 0.0, U128_MAX);
    CHECK(__fixunstfti, 0x1p128, 1.0, U128_MAX);
    CHECK(__fixunstfti, 1.0, -0x1p-60, 0);

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
