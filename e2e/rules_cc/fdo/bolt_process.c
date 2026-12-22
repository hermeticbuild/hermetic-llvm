// Count one call before fork, one in each child and one in the parent.
#include <sys/wait.h>
#include <unistd.h>

static volatile int value;

__attribute__((noinline)) void mark(void) { ++value; }

int main(int argc, char **argv) {
    mark();
    if (argc > 1)
        return 0;
    for (int fresh = 0; fresh < 2; ++fresh) {
        pid_t child = fork();
        if (child < 0)
            return 1;
        if (!child) {
            if (chdir("/tmp"))
                return 2;
            if (fresh) {
                execl("/proc/self/exe", argv[0], "child", (char *)0);
                return 3;
            }
            mark();
            return 0;
        }
        int status;
        if (waitpid(child, &status, 0) != child || status != 0)
            return 4;
    }
    mark();
    return 0;
}
