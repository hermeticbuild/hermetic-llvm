#include <stdio.h>
#include <string.h>

// When scaling an __ibm128 overflows its high-order double, the result is the
// canonical infinity, whose low-order double is +0. LLVM's constant folder
// used to scale the two doubles on their own, so it folded ldexp of
// (2^1000, -2^10) by 100 to (inf, -2^110), which does not compare equal to
// infinity.

int main(void) {
#if __has_builtin(__builtin_elementwise_ldexp)
    // Built with -O2, so that this folds to a constant.
    const __ibm128 big = (__ibm128)0x1p1000 - 0x1p10;
    const __ibm128 r = __builtin_elementwise_ldexp(big, 100);
    double d[2];
    memcpy(d, &r, sizeof d);
    if (r != __builtin_inf() || d[0] != __builtin_inf() || d[1] != 0.0 || __builtin_signbit(d[1])) {
        printf("ldexp((0x1p+1000, -0x1p+10), 100) = (%a, %a), want (inf, 0x0p+0)\n", d[0], d[1]);
        return 1;
    }
#endif
    printf("ok\n");
    return 0;
}
