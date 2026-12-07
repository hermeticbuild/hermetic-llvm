#include <cxxabi.h>
#include <cstdlib>
#include <cstring>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

int main() {
  int status = -1;
  char* name = abi::__cxa_demangle("_Z3foov", nullptr, nullptr, &status);
  const bool demangled = status == 0 && name && std::strcmp(name, "foo()") == 0;
  std::free(name);
  if (!demangled) return 1;

  std::istringstream input("42");
  int value = 0;
  input >> value;
  if (value != 42) return 2;
  std::vector<std::string> values = {"musl"};
  try {
    throw std::runtime_error(values.at(0));
  } catch (const std::runtime_error& error) {
    return std::strcmp(error.what(), "musl") == 0 ? 0 : 3;
  }
}
