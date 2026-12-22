#include <stdio.h>

typedef unsigned __int128 u128;

// Clang lowers this conversion to compiler-rt's __fixunstfti. On
// little-endian PowerPC, the low double of x is negative.
volatile __ibm128 x = (__ibm128)0x1p120 - (__ibm128)0x1p64;

int main(void) {
    u128 got = (u128)x;
    u128 want = ((u128)1 << 120) - ((u128)1 << 64);
    printf("%llx %llx\n", (unsigned long long)(got >> 64), (unsigned long long)got);
    return got != want;
}
