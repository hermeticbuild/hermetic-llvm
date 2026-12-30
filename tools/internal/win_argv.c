#include "tools/internal/win_argv.h"

#include <errno.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

char *win_quote_arg(const char *arg) {
  size_t len = strlen(arg);
  int needs_quotes = (len == 0);
  for (size_t i = 0; i < len && !needs_quotes; ++i) {
    char c = arg[i];
    if (c == ' ' || c == '\t' || c == '\n' || c == '\v' || c == '"') {
      needs_quotes = 1;
    }
  }

  if (!needs_quotes) {
    char *copy = (char *)malloc(len + 1);
    if (copy == NULL) {
      errno = ENOMEM;
      return NULL;
    }
    memcpy(copy, arg, len + 1);
    return copy;
  }

  // Worst case: every byte doubled, plus opening/closing quotes and '\0'.
  char *out = (char *)malloc(len * 2 + 3);
  if (out == NULL) {
    errno = ENOMEM;
    return NULL;
  }

  char *dst = out;
  *dst++ = '"';
  for (const char *p = arg; *p != '\0';) {
    size_t backslashes = 0;
    while (*p == '\\') {
      ++backslashes;
      ++p;
    }
    if (*p == '\0') {
      memset(dst, '\\', backslashes * 2);
      dst += backslashes * 2;
      break;
    }
    if (*p == '"') {
      memset(dst, '\\', backslashes * 2 + 1);
      dst += backslashes * 2 + 1;
      *dst++ = '"';
      ++p;
    } else {
      memset(dst, '\\', backslashes);
      dst += backslashes;
      *dst++ = *p++;
    }
  }
  *dst++ = '"';
  *dst = '\0';
  return out;
}

#ifdef _WIN32

intptr_t win_spawnv(int mode, const char *cmdname, const char *const *argv) {
  size_t argc = 0;
  while (argv[argc] != NULL) {
    ++argc;
  }

  char **quoted = (char **)malloc((argc + 1) * sizeof(*quoted));
  if (quoted == NULL) {
    errno = ENOMEM;
    return -1;
  }

  for (size_t i = 0; i < argc; ++i) {
    quoted[i] = win_quote_arg(argv[i]);
    if (quoted[i] == NULL) {
      for (size_t j = 0; j < i; ++j) {
        free(quoted[j]);
      }
      free(quoted);
      errno = ENOMEM;
      return -1;
    }
  }
  quoted[argc] = NULL;

  intptr_t status = _spawnv(mode, cmdname, (const char *const *)quoted);
  int saved_errno = errno;
  for (size_t i = 0; i < argc; ++i) {
    free(quoted[i]);
  }
  free(quoted);
  errno = saved_errno;
  return status;
}

#endif  // _WIN32
