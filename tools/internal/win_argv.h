#ifndef TOOLS_INTERNAL_WIN_ARGV_H_
#define TOOLS_INTERNAL_WIN_ARGV_H_

// Quotes argv elements according to Microsoft's CommandLineToArgvW / CRT
// parsing rules before passing them to _spawnv / _wspawnv, which concatenate
// argv elements with spaces without quoting.

#include <stdint.h>

#ifdef _WIN32
#include <process.h>
#endif

char *win_quote_arg(const char *arg);

#ifdef _WIN32
intptr_t win_spawnv(int mode, const char *cmdname, const char *const *argv);
#endif

#endif  // TOOLS_INTERNAL_WIN_ARGV_H_
