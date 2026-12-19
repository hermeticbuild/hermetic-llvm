#include <cosmo.h>

#if __COSMOPOLITAN__ != 501000000
#error Expected the Cosmopolitan 5.1.0 headers
#endif

int exchange_c_tls(int next) {
    static _Thread_local int value = 42;
    int previous = value;
    value = next;
    return previous;
}
