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

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
