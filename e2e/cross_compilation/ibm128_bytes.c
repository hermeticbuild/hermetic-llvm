#include <stdio.h>
#include <string.h>

// An __ibm128 is two doubles, the high-order one at the lower address, in
// either byte order. Copies and integer views of a constant must keep that
// layout; on big-endian targets, SelectionDAG used to swap the doubles of a
// constant bitcast to an integer, so copying (__ibm128)1.0 into two doubles
// gave (0, 1).

int main(void) {
    int failures = 0;

    const __ibm128 one = 1.0;
    double d[2];
    memcpy(d, &one, sizeof d);
    if (d[0] != 1.0 || d[1] != 0.0) {
        printf("memcpy of (__ibm128)1.0 = (%a, %a), want (0x1p+0, 0x0p+0)\n", d[0], d[1]);
        failures++;
    }

    // The high-order double is at the lower address, so it is the high half
    // of the integer on big-endian targets and the low half on little-endian.
    unsigned __int128 bits;
    memcpy(&bits, &one, sizeof bits);
#if __BYTE_ORDER__ == __ORDER_BIG_ENDIAN__
    const unsigned long long high = (unsigned long long)(bits >> 64), low = (unsigned long long)bits;
#else
    const unsigned long long high = (unsigned long long)bits, low = (unsigned long long)(bits >> 64);
#endif
    if (high != 0x3ff0000000000000ULL || low != 0) {
        printf("integer view of (__ibm128)1.0 = (%016llx, %016llx), want (3ff0000000000000, 0)\n", high, low);
        failures++;
    }

    // The bytes of the constant must match those of the same value computed
    // at run time.
    volatile double one_hi = 1.0;
    const __ibm128 runtime = one_hi;
    unsigned char a[16], b[16];
    memcpy(a, &one, sizeof a);
    memcpy(b, &runtime, sizeof b);
    if (memcmp(a, b, sizeof a) != 0) {
        printf("bytes of (__ibm128)1.0:");
        for (int i = 0; i < 16; ++i)
            printf(" %02x", a[i]);
        printf("\nbytes at run time:     ");
        for (int i = 0; i < 16; ++i)
            printf(" %02x", b[i]);
        printf("\n");
        failures++;
    }

    if (failures == 0)
        printf("ok\n");
    return failures != 0;
}
