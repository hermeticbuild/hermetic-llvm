// Volatile loads keep the two paths observable even though both biases are zero.
static volatile int positive_bias, negative_bias;

static inline int adjust(int value) {
    if (value > 0) {
        return value + positive_bias;
    }
    return value - negative_bias;
}

extern "C" __attribute__((noinline)) int first(int value) {
    return adjust(value);
}

extern "C" __attribute__((noinline)) int second(int value) {
    return -adjust(value);
}

extern "C" __attribute__((noinline)) int twice(int value) {
    return first(value) + second(-value);
}
