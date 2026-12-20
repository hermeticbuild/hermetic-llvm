// Both processes must flush even when the child changes directories.
#include <sys/wait.h>
#include <unistd.h>

static volatile int value;

__attribute__((noinline)) void mark(void) { ++value; }

int main(void) {
    pid_t child = fork();
    if (child < 0)
        return 1;
    if (!child && chdir("/tmp"))
        return 2;
    mark();
    if (child) {
        int status;
        if (waitpid(child, &status, 0) != child || status != 0)
            return 3;
    }
    return 0;
}
