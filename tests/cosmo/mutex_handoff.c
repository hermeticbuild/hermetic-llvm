#include <libc/cosmo.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_t waiter;
static bool join_after_release;

struct nsync_mu_s_;
int __real_nsync_mu_unlock(struct nsync_mu_s_ *);

int __wrap_nsync_mu_unlock(struct nsync_mu_s_ *mu) {
    if ((void *)mu != mutex._nsync || !join_after_release)
        return __real_nsync_mu_unlock(mu);

    join_after_release = false;
    int error = __real_nsync_mu_unlock(mu);
    // Let the next owner destroy the mutex and reuse its storage
    // before the first pthread_mutex_unlock returns.
    if (error || pthread_join(waiter, NULL)) abort();
    return error;
}

static void *reuse_storage(void *arg) {
    volatile uintptr_t frame = (uintptr_t)__builtin_frame_address(0);
    if (frame % 16) {
        fputs("pthread_create misaligned the thread stack\n", stderr);
        abort();
    }
    if (pthread_mutex_lock(&mutex) || pthread_mutex_unlock(&mutex) ||
        pthread_mutex_destroy(&mutex)) abort();
    memset(&mutex, 0, sizeof(mutex));
    return arg;
}

int main(void) {
    size_t size = 128 * 1024, guard = 0;
    void *stack;
    pthread_attr_t attr;
    // pthread_create must align the callback stack even when its end
    // is only 8-byte aligned.
    if (cosmo_stack_alloc(&size, &guard, &stack) || pthread_attr_init(&attr) ||
        pthread_attr_setstack(&attr, stack, size - 8) ||
        pthread_mutex_lock(&mutex) ||
        pthread_create(&waiter, &attr, reuse_storage, NULL) ||
        pthread_attr_destroy(&attr)) abort();
    join_after_release = true;
    if (pthread_mutex_unlock(&mutex) || join_after_release) abort();

    if (cosmo_stack_free(stack, size, guard)) abort();
    const unsigned char zero[sizeof(mutex)] = {0};
    if (memcmp(&mutex, zero, sizeof(mutex))) {
        fputs("pthread_mutex_unlock overwrote the destroyed mutex\n", stderr);
        return 1;
    }
    return 0;
}
