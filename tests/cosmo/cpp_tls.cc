#include <cstdlib>
#include <thread>

extern "C" int exchange_c_tls(int next);

static thread_local volatile int cpp_tls = 21;

bool check_thread_tls() {
    if (exchange_c_tls(7) != 42) return false;
    cpp_tls = 9;
    std::thread worker([] {
        if (exchange_c_tls(3) != 42 || cpp_tls != 21) std::abort();
        cpp_tls = 6;
    });
    worker.join();
    return exchange_c_tls(0) == 7 && cpp_tls == 9;
}
