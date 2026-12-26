// Checks that this program and the libc++ it loads agree on std::string's
// layout. _LIBCPP_ABI_ALTERNATE_STRING_LAYOUT changes the layout but no symbol
// name, so a libc++ that disagrees about the macro loads, but reads other
// bytes. ALTERNATE_STRING_LAYOUT says whether the build should define it.

#include <cstddef>
#include <cstdio>
#include <string>

#ifdef _LIBCPP_ABI_ALTERNATE_STRING_LAYOUT
static_assert(ALTERNATE_STRING_LAYOUT, "built with an unexpected ABI define");
#else
static_assert(!ALTERNATE_STRING_LAYOUT, "built without the ABI define");
#endif

// libc++ compiles basic_string<char>::copy into the library. Calling it through
// a volatile pointer keeps the compiler from inlining it.
using StringCopy = std::size_t (std::string::*)(char *, std::size_t,
                                                std::size_t) const;
static StringCopy volatile string_copy = &std::string::copy;

int main() {
  const std::string s = "Bc";
  char copied = '\0';
  (s.*string_copy)(&copied, 1, 0);
  if (s[0] != 'B' || copied != 'B') {
    std::fprintf(stderr, "s[0] is '%c' and string::copy gave '%c', not 'B'\n",
                 s[0], copied);
    return 1;
  }
  return 0;
}
