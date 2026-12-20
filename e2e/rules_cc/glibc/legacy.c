#include <dlfcn.h>
#include <pthread.h>

// Model existing x86-64 objects that name pre-merge symbol versions.
__asm__(".symver pthread_create,pthread_create@GLIBC_2.2.5");
__asm__(".symver dlopen,dlopen@GLIBC_2.2.5");

int legacy_start(pthread_t *thread, void *(*run)(void *)) {
    return pthread_create(thread, 0, run, dlopen(0, RTLD_LAZY));
}
