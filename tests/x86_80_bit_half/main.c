// Converts between long double (x87 80-bit) and _Float16, which on x86_64
// lowers to calls of compiler-rt's __extendhfxf2 and __truncxfhf2. On macOS,
// clang widens through float instead, calling __extendhfsf2. The volatile
// variables keep clang from folding the conversions at compile time.
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static int check_trunc(long double value, uint16_t want) {
    volatile long double ld = value;
    volatile _Float16 h = (_Float16)ld;  // __truncxfhf2
    _Float16 got = h;
    uint16_t bits;
    memcpy(&bits, &got, sizeof bits);
    if (bits != want) {
        printf("(_Float16)%La gave 0x%04x, want 0x%04x\n", value, bits, want);
        return 1;
    }
    return 0;
}

int main(void) {
    int failed = 0;

    volatile long double ld = 1.5L;
    volatile _Float16 h = (_Float16)ld;  // __truncxfhf2
    volatile long double back = h;       // __extendhfxf2, or __extendhfsf2 on macOS
    if (back != 1.5L) {
        printf("long double -> _Float16 -> long double gave %Lf\n", (long double)back);
        failed = 1;
    }

    // Values that rounding to float first moves onto the midpoint between two
    // halves, from which the second rounding goes the wrong way
    // (llvm/llvm-project#241841, carried as a patch).
    failed |= check_trunc(0x1.0020008p0L, 0x3c01);             // 1 + 2^-11 + 2^-25
    failed |= check_trunc(1.0L + 0x1p-11L + 0x1p-40L, 0x3c01);
    failed |= check_trunc(65520.0L - 0x1p-20L, 0x7bff);        // not infinity
    failed |= check_trunc(-(65520.0L - 0x1p-30L), 0xfbff);
    failed |= check_trunc(0x1p-25L + 0x1p-60L, 0x0001);        // smallest subnormal

    return failed;
}
