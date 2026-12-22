#include <stdio.h>

// Clang lowers __ibm128 addition to compiler-rt's __gcc_qadd.
volatile __ibm128 a = 1, b = 2;

int main(void) {
    __ibm128 sum = a + b;
    printf("%g\n", (double)sum);
    return sum != 3;
}
