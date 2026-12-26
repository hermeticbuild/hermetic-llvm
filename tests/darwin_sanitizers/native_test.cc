#include <cstdlib>
#include <sstream>
#include <stdexcept>
#include <string>

#if !defined(__clang__) || __clang_major__ != EXPECTED_LLVM_MAJOR
#error "Register hermetic-llvm's selected compiler; do not verify with the system toolchain."
#endif

static_assert(__has_feature(address_sanitizer) == EXPECTED_ASAN);
static_assert(__has_feature(undefined_behavior_sanitizer) == EXPECTED_UBSAN);
static_assert(__has_feature(function_sanitizer) == EXPECTED_FUNCTION);
static_assert(__has_feature(cxx_exceptions) == EXPECTED_EXCEPTIONS);

int main() {
  std::istringstream input("42");
  int value;
  input >> value;
  if (value != 42) return 1;
  int* memory = static_cast<int*>(std::malloc(sizeof(int)));
  if (!memory) return 2;
  *memory = value;
  const int result = *memory;
  std::free(memory);
  if (result != 42) return 3;
#if defined(__cpp_exceptions)
  try {
    throw std::runtime_error("typed catch");
  } catch (const std::runtime_error& error) {
    return std::string(error.what()) == "typed catch" ? 0 : 4;
  }
  return 5;
#else
  return 0;
#endif
}
