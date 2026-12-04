// Built with treat_warnings_as_errors: the toolchain's own compile and link
// flags and the C++ standard library headers must not produce warnings.
#include <cstdio>
#include <string>
#include <vector>

int main() {
  std::vector<std::string> words = {"treat", "warnings", "as", "errors"};
  std::size_t length = 0;
  for (const std::string& word : words) {
    length += word.size();
  }
  std::printf("%zu\n", length);
  return length == 21 ? 0 : 1;
}
