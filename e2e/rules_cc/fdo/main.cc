#include <cstdio>
#include <cstdlib>

extern "C" int twice(int);

int main(int argc, char **argv) {
    if (argc == 1) {
        return twice(21) != 42;
    }

    const char *expected = std::getenv("EXPECTED");
    if (argc != 2 || !expected) {
        return 2;
    }
    FILE *input = std::fopen(argv[1], "r");
    if (!input) {
        std::perror(argv[1]);
        return 3;
    }
    int total = 0;
    int value;
    while (std::fscanf(input, "%d", &value) == 1) {
        total += twice(value);
    }
    std::fclose(input);
    return total != std::atoi(expected);
}
