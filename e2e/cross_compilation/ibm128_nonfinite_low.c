#include <stdio.h>
#include <string.h>

// The low-order double of an __ibm128 is not significant when it is not
// finite. LLVM's APFloat used to add it in anyway when it converted a
// ppc_fp128 to its legacy 106-bit format, as it does to fold a division, so
// Clang folded (1, inf) / 1 to infinity rather than to 1.

struct D {
    double d[2];
};

static const __ibm128 q = __builtin_bit_cast(__ibm128, (struct D){{1.0, __builtin_inf()}}) / 1;

int main(void) {
    double d[2];
    memcpy(d, &q, sizeof d);
    if (d[0] != 1.0 || d[1] != 0.0) {
        printf("(1, inf) / 1 = (%a, %a), want (0x1p+0, 0x0p+0)\n", d[0], d[1]);
        return 1;
    }
    printf("ok\n");
    return 0;
}
