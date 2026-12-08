#include <dlfcn.h>
#include <pthread.h>

static void *noop(void *arg) {
  return arg;
}

int spawn_and_dlopen(const char *path) {
  pthread_t thread;
  int rc = pthread_create(&thread, 0, noop, 0);
  if (rc == 0) {
    pthread_join(thread, 0);
  }
  void *handle = dlopen(path, RTLD_LAZY);
  if (handle != 0) {
    dlclose(handle);
  }
  return rc;
}
