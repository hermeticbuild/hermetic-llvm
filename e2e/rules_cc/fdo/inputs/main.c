// Invoke the declared helper as a tool and keep this process's counters.
#include <sys/wait.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc == 1)
        return 0;
    pid_t child = fork();
    if (child < 0)
        return 1;
    if (!child) {
        execlp(argv[1], argv[1], (char *)0);
        _exit(2);
    }
    int status;
    return waitpid(child, &status, 0) != child || status != 0;
}
