#include <stdio.h>
#include <string.h>

// An __ibm128 is two doubles, the high-order one at the lower address, in
// either byte order. Clang's constant evaluator used to bit-cast a ppc_fp128
// with its two doubles swapped on big-endian targets, so the constant
// __builtin_bit_cast(struct D, (__ibm128)1.0) was (0, 1).

struct D {
    double d[2];
};

static const struct D d = __builtin_bit_cast(struct D, (__ibm128)1.0);
static const unsigned __int128 bits = __builtin_bit_cast(unsigned __int128, (__ibm128)1.0);
static const __ibm128 from_d = __builtin_bit_cast(__ibm128, (struct D){{1.0, 0.0}});

int main(void) {
    int failures = 0;

    if (d.d[0] != 1.0 || d.d[1] != 0.0) {
        printf("bit cast of (__ibm128)1.0 to two doubles = (%a, %a), want (0x1p+0, 0x0p+0)\n", d.d[0],
               d.d[1]);
        failures++;
    }

    // The high-order double is the high half of the integer on big-endian
    // targets and the low half on little-endian targets.
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
    const unsigned long long high = (unsigned long long)(bits >> 64), low = (unsigned long long)bits;
#else
    const unsigned long long high = (unsigned long long)bits, low = (unsigned long long)(bits >> 64);
#endif
    if (high != 0x3ff0000000000000ULL || low != 0) {
        printf("bit cast of (__ibm128)1.0 to an integer = (%016llx, %016llx), want (3ff0000000000000, 0)\n",
               high, low);
        failures++;
    }

    // The bit cast of (1.0, 0.0) must have the bytes of the same value
    // computed at run time.
    volatile double one_hi = 1.0;
    const __ibm128 runtime = one_hi;
    unsigned char a[16], b[16];
    memcpy(a, &from_d, sizeof a);
    memcpy(b, &runtime, sizeof b);
    if (memcmp(a, b, sizeof a) != 0) {
        printf("bytes of the bit cast of (1.0, 0.0):");
        for (int i = 0; i < 16; ++i)
            printf(" %02x", a[i]);
        printf("\nbytes of (__ibm128)1.0 at run time:  ");
        for (int i = 0; i < 16; ++i)
            printf(" %02x", b[i]);
        printf("\n");
        failures++;
    }

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
