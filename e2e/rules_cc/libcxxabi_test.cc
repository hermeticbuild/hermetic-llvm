// Register a thread-local destructor through libc++abi.
#include <cstdlib>

static bool destroyed;

struct Local {
  ~Local() { destroyed = true; }
};

int main() {
  std::atexit([] {
    if (!destroyed)
      std::abort();
  });
  thread_local Local local;
}
