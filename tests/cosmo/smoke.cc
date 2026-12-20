#include <cstdio>
#include <stdexcept>

bool check_thread_tls();

int main() {
    if (!check_thread_tls()) return 1;
#ifdef __x86_64__
    // Keep CF live across the movq that tlscc replaces.
    bool carry;
    asm volatile("stc\n\tmovq\t%%fs:0, %%rax" : "=@ccc"(carry) : : "rax");
    if (!carry) {
        std::fputs("tlscc cleared the carry flag\n", stderr);
        return 2;
    }
#endif
    try {
        throw std::runtime_error("Cosmopolitan C and C++ TLS OK");
    } catch (const std::runtime_error &error) {
        std::puts(error.what());
    }
}
