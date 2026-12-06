// std::ctype<char>::classic_table() must return the "C" locale's table no
// matter which locale the calling thread has. Unpatched libc++ returns
// __pctype_func() on Windows: the table of the calling thread's current locale.
// The classic ctype<char> facet caches that pointer for the life of the
// process, and the CRT frees the table when the locale is replaced, so
// iostream parsing later reads freed memory.
//
// This test gives the thread a CP1252 locale, where bytes such as 0xE9 ('é')
// are letters, and checks that classic_table() still matches the "C" table.

#include <ctype.h>
#include <locale.h>

#include <cstdio>
#include <locale>

int main() {
    // The thread starts in the "C" locale, whose table is static CRT data that
    // is never freed, so it is safe to keep this pointer.
    const unsigned short* const c_table = __pctype_func();

    // Give this thread its own locale, as libc++'s __locale_guard does.
    if (_configthreadlocale(_ENABLE_PER_THREAD_LOCALE) == -1) {
        std::fprintf(stderr, "_configthreadlocale failed\n");
        return 1;
    }
    if (setlocale(LC_ALL, ".1252") == nullptr) {
        std::fprintf(stderr, "setlocale(LC_ALL, \".1252\") failed\n");
        return 1;
    }
    if (!(__pctype_func()[0xE9] & _ALPHA)) {
        std::fprintf(stderr, "CP1252 locale does not classify 0xE9 as a letter\n");
        return 1;
    }

    const std::ctype<char>::mask* const classic = std::ctype<char>::classic_table();
    int mismatches = 0;
    for (int i = 0; i < static_cast<int>(std::ctype<char>::table_size); ++i) {
        if (classic[i] != c_table[i]) {
            if (mismatches < 8) {
                std::fprintf(stderr, "classic_table()[0x%02X] = 0x%04X, \"C\" locale has 0x%04X\n", i,
                             static_cast<unsigned>(classic[i]), static_cast<unsigned>(c_table[i]));
            }
            ++mismatches;
        }
    }

    setlocale(LC_ALL, "C");
    _configthreadlocale(_DISABLE_PER_THREAD_LOCALE);

    if (mismatches != 0) {
        std::fprintf(stderr, "classic_table() differs from the \"C\" locale in %d entries\n", mismatches);
        return 1;
    }
    return 0;
}
