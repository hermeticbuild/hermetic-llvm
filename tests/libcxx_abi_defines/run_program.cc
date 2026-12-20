// Runs each program at the runfiles paths in $PROGRAMS, separated by spaces,
// and fails if one fails. Built with the default ABI and linked to libc++
// dynamically, this runner stages its own libc++ in the runfiles tree it
// shares with the programs.

#include <sys/wait.h>
#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <sstream>
#include <string>

int main() {
  const char *programs = std::getenv("PROGRAMS");
  if (programs == nullptr) {
    std::fprintf(stderr, "PROGRAMS is not set\n");
    return 1;
  }
  int runs = 0;
  int failures = 0;
  std::istringstream paths(programs);
  for (std::string path; paths >> path; ++runs) {
    const pid_t pid = fork();
    if (pid < 0) {
      std::perror("fork");
      return 1;
    }
    if (pid == 0) {
      execl(path.c_str(), path.c_str(), static_cast<char *>(nullptr));
      std::perror(path.c_str());
      _exit(127);
    }
    int status = 0;
    if (waitpid(pid, &status, 0) != pid) {
      std::perror("waitpid");
      return 1;
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
      std::fprintf(stderr, "%s failed, wait status %d\n", path.c_str(), status);
      ++failures;
    }
  }
  if (runs == 0) {
    std::fprintf(stderr, "PROGRAMS names no program\n");
    return 1;
  }
  return failures == 0 ? 0 : 1;
}
