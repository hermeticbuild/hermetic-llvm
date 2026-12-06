#ifndef HERMETIC_LLVM_E2E_WINDOWS_CLASSIC_CTYPE_TABLE_CHECK_H_
#define HERMETIC_LLVM_E2E_WINDOWS_CLASSIC_CTYPE_TABLE_CHECK_H_

// std::ctype<char>::classic_table() must return the "C" locale's table no
// matter which locale the calling thread has. Unpatched libc++ returns
// __pctype_func() on Windows: the table of the calling thread's current locale.
// Every ctype<char> built with a null table (the classic facet and every
// ctype_byname<char>) caches that pointer, and the CRT frees the table when the
// locale is replaced, so iostream parsing later reads freed memory.
//
// This check gives the thread a CP1252 locale, where bytes such as 0xE9 ('é')
// are letters but are not in "C", and checks that classic_table() still matches
// the "C" table. It restores the thread's locale settings before returning.

#include <ctype.h>
#include <locale.h>

#include <cstdio>
#include <locale>

namespace windows_classic_ctype_table_check {

// classic_table() is a protected member in the standard; libc++ makes it
// public. A derived class can reach it either way.
struct ClassicTable : std::ctype<char> {
    using std::ctype<char>::classic_table;
};

// Returns true if classic_table() matches the "C" locale's table.
inline bool Run() {
    // The thread starts in the "C" locale, whose table is static CRT data that
    // is never freed, so it is safe to keep this pointer.
    const unsigned short* const c_table = __pctype_func();
    if (c_table[0xE9] & _ALPHA) {
        std::fprintf(stderr, "the \"C\" locale classifies 0xE9 as a letter, so this check proves nothing\n");
        return false;
    }

    // Give this thread its own locale, as libc++'s __locale_guard does.
    const int previous_mode = _configthreadlocale(_ENABLE_PER_THREAD_LOCALE);
    if (previous_mode == -1) {
        std::fprintf(stderr, "_configthreadlocale failed\n");
        return false;
    }
    bool ok = true;
    if (setlocale(LC_ALL, ".1252") == nullptr) {
        std::fprintf(stderr, "setlocale(LC_ALL, \".1252\") failed\n");
        ok = false;
    } else if (!(__pctype_func()[0xE9] & _ALPHA)) {
        std::fprintf(stderr, "the CP1252 locale does not classify 0xE9 as a letter\n");
        ok = false;
    } else {
        const std::ctype<char>::mask* const classic = ClassicTable::classic_table();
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
        if (mismatches != 0) {
            std::fprintf(stderr, "classic_table() differs from the \"C\" locale in %d entries\n", mismatches);
            ok = false;
        }
    }

    setlocale(LC_ALL, "C");
    _configthreadlocale(previous_mode);
    return ok;
}

}  // namespace windows_classic_ctype_table_check

#endif
