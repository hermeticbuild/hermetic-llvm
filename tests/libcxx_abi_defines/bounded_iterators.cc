// Checks that @llvm//config:libcxx_abi_defines reaches libc++'s __config_site,
// that libc++ itself was built from the same __config_site, and that libc++'s
// fast hardening mode then traps an access past the end through an iterator or
// through unique_ptr<T[]>::operator[].

#include <sys/wait.h>
#include <unistd.h>

#include <array>
#include <cstdio>
#include <memory>
#include <string>
#include <type_traits>
#include <vector>

#if !defined(_LIBCPP_ABI_BOUNDED_ITERATORS_IN_STRING) || \
    !defined(_LIBCPP_ABI_BOUNDED_ITERATORS_IN_VECTOR) || \
    !defined(_LIBCPP_ABI_BOUNDED_ITERATORS_IN_STD_ARRAY) || \
    !defined(_LIBCPP_ABI_BOUNDED_UNIQUE_PTR)
#error "the ABI defines of @llvm//config:libcxx_abi_defines are missing"
#endif

static_assert(!std::is_pointer_v<std::array<int, 4>::iterator>,
              "std::array's iterator is a pointer without bounds");
static_assert(sizeof(std::unique_ptr<int[]>) > sizeof(int *),
              "unique_ptr<int[]> does not carry its array's size");

// The checks above see only the headers. libc++ compiles
// basic_string<char>::insert(const_iterator, char) into the library, and the
// function's symbol names const_iterator's type, which
// _LIBCPP_ABI_BOUNDED_ITERATORS_IN_STRING changes. Calling it through a
// volatile pointer keeps the compiler from inlining it, so this binary links
// only against a libc++ built with the same macros.
using StringInsert = std::string::iterator (std::string::*)(
    std::string::const_iterator, char);
static StringInsert volatile string_insert = &std::string::insert;

static volatile int sink;

// Runs `access` in a child process and returns whether a signal ended it.
template <typename F> static bool traps(F access) {
  const pid_t pid = fork();
  if (pid < 0) {
    std::perror("fork");
    return false;
  }
  if (pid == 0) {
    access();
    _exit(0);
  }
  int status = 0;
  if (waitpid(pid, &status, 0) != pid) {
    std::perror("waitpid");
    return false;
  }
  return WIFSIGNALED(status);
}

int main() {
  int failures = 0;
  std::string s = "ac";
  (s.*string_insert)(s.cbegin() + 1, 'b');
  if (s != "abc") {
    std::fprintf(stderr, "string::insert gave \"%s\", not \"abc\"\n",
                 s.c_str());
    ++failures;
  }
  if (!traps([] {
        std::vector<int> v(4);
        sink = *(v.begin() + 4);
      })) {
    std::fprintf(stderr, "a vector iterator past the end did not trap\n");
    ++failures;
  }
  if (!traps([] {
        std::array<int, 4> a{};
        sink = *(a.begin() + 4);
      })) {
    std::fprintf(stderr, "an array iterator past the end did not trap\n");
    ++failures;
  }
  if (!traps([] {
        auto p = std::make_unique<int[]>(4);
        sink = p[4];
      })) {
    std::fprintf(stderr, "unique_ptr<int[]> past its array did not trap\n");
    ++failures;
  }
  return failures == 0 ? 0 : 1;
}
