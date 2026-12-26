// Runs each program at the runfiles paths in $PROGRAMS, separated by spaces,
// and fails if one fails.
//
// The programs run from a copy of their runfiles without symlinks, which is
// what remote execution gives them. A loader resolves $ORIGIN through
// symlinks, so in place a program could load a library from bazel-out that
// Bazel did not stage, or miss one that Bazel did not download.

#include <sys/wait.h>
#include <unistd.h>

#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <sstream>
#include <string>

namespace fs = std::filesystem;

int main() {
  const char *programs = std::getenv("PROGRAMS");
  const char *tmpdir = std::getenv("TEST_TMPDIR");
  if (programs == nullptr || tmpdir == nullptr) {
    std::fprintf(stderr, "PROGRAMS or TEST_TMPDIR is not set\n");
    return 1;
  }
  const fs::path root = fs::path(tmpdir) / "runfiles";
  fs::create_directory(root);
  // The programs' RUNPATHs lead to the _solib_<toolchain> directory here.
  for (const fs::directory_entry &entry : fs::directory_iterator(".")) {
    const fs::path name = entry.path().filename();
    if (name.string().rfind("_solib_", 0) == 0) {
      fs::copy(entry.path(), root / name, fs::copy_options::recursive);
    }
  }
  int runs = 0;
  int failures = 0;
  std::istringstream paths(programs);
  for (std::string path; paths >> path; ++runs) {
    const fs::path program = root / path;
    fs::create_directories(program.parent_path());
    fs::copy_file(path, program);
    const pid_t pid = fork();
    if (pid < 0) {
      std::perror("fork");
      return 1;
    }
    if (pid == 0) {
      execl(program.c_str(), program.c_str(), static_cast<char *>(nullptr));
      std::perror(program.c_str());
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
