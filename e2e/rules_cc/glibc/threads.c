#include <dlfcn.h>
#include <pthread.h>

int start(pthread_t *thread, void *(*run)(void *)) {
    return pthread_create(thread, 0, run, dlopen(0, RTLD_LAZY));
}
