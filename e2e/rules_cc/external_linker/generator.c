// Generate a source-built linker stand-in for the analysis tests.
#include <stdio.h>

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    FILE *out = fopen(argv[1], "w");
    if (!out) return 1;
    fputs("int main(void) { return 1; }\n", out);
    return fclose(out) != 0;
}
