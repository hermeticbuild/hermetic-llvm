// Use libc++ thread and clock operations without creating application threads.
#include <chrono>
#include <thread>

int main() {
  using namespace std::chrono;
  auto start = steady_clock::now();
  std::this_thread::sleep_for(milliseconds(1));
  return steady_clock::now() < start;
}
