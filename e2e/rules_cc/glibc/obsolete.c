// glibc 2.34 keeps pthread_yield for old binaries only.
extern int pthread_yield(void);

int probe(void) {
    return pthread_yield();
}
