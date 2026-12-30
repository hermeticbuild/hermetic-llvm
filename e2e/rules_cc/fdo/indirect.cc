#include <cstring>

extern "C" __attribute__((noinline)) int alpha(int value) { return value + 1; }

extern "C" __attribute__((noinline)) int beta(int value) { return value + 2; }

// A volatile pointer keeps the call indirect so LLVM profiles its targets.
static int (*volatile target)(int);

extern "C" __attribute__((noinline)) int dispatch(int value) {
    return target(value);
}

int main(int argc, char **argv) {
    if (argc != 2) {
        return 2;
    }
    target = std::strcmp(argv[1], "beta") == 0 ? beta : alpha;
    return dispatch(0) < 0;
}
