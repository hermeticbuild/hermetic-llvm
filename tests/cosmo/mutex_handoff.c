#include <pthread.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_t waiter;
static _Thread_local bool join_after_release;

struct nsync_mu_s_;
int __real_nsync_mu_unlock(struct nsync_mu_s_ *);

int __wrap_nsync_mu_unlock(struct nsync_mu_s_ *mu) {
    int error = __real_nsync_mu_unlock(mu);
    if ((void *)mu == mutex._nsync && join_after_release) {
        // Let the next owner destroy the mutex and reuse its storage
        // before the first pthread_mutex_unlock returns.
        join_after_release = false;
        if (error || pthread_join(waiter, NULL)) abort();
    }
    return error;
}

static void *reuse_storage(void *arg) {
    if (pthread_mutex_lock(&mutex) || pthread_mutex_unlock(&mutex) ||
        pthread_mutex_destroy(&mutex)) abort();
    memset(&mutex, 0, sizeof(mutex));
    return arg;
}

int main(void) {
    if (pthread_mutex_lock(&mutex) ||
        pthread_create(&waiter, NULL, reuse_storage, NULL)) abort();
    join_after_release = true;
    if (pthread_mutex_unlock(&mutex) || join_after_release) abort();

    const unsigned char zero[sizeof(mutex)] = {0};
    if (memcmp(&mutex, zero, sizeof(mutex))) {
        fputs("pthread_mutex_unlock overwrote the destroyed mutex\n", stderr);
        return 1;
    }
    return 0;
}
