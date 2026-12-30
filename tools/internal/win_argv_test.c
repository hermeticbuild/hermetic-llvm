#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "tools/internal/win_argv.h"

struct quote_case {
  const char *input;
  const char *expected;
};

static const struct quote_case kQuoteCases[] = {
    {"plain", "plain"},
    {"-DFOO=1", "-DFOO=1"},
    {"C:\\path\\without\\spaces\\", "C:\\path\\without\\spaces\\"},
    {"", "\"\""},
    {"two words", "\"two words\""},
    {"tab\there", "\"tab\there\""},
    {"a\"b", "\"a\\\"b\""},
    {"a\\\"b", "\"a\\\\\\\"b\""},
    {"a\\\\\"b", "\"a\\\\\\\\\\\"b\""},
    {"trailing backslash \\", "\"trailing backslash \\\\\""},
    {"two trailing \\\\", "\"two trailing \\\\\\\\\""},
    {"-DFOO=\"bar baz\"", "\"-DFOO=\\\"bar baz\\\"\""},
    {"C:\\Program Files\\LLVM\\bin\\clang++.exe",
     "\"C:\\Program Files\\LLVM\\bin\\clang++.exe\""},
};

static int test_quote_arg(void) {
  int failures = 0;
  size_t count = sizeof(kQuoteCases) / sizeof(kQuoteCases[0]);
  for (size_t i = 0; i < count; ++i) {
    char *actual = win_quote_arg(kQuoteCases[i].input);
    if (actual == NULL || strcmp(actual, kQuoteCases[i].expected) != 0) {
      fprintf(stderr, "FAIL: case %zu: got [%s], want [%s]\n", i,
              actual ? actual : "(null)", kQuoteCases[i].expected);
      ++failures;
    }
    free(actual);
  }
  return failures;
}

static int verify_received_args(int argc, char **argv) {
  size_t expected_count = sizeof(kQuoteCases) / sizeof(kQuoteCases[0]);
  if ((size_t)(argc - 2) != expected_count) {
    fprintf(stderr, "FAIL: expected %zu args, got %d\n", expected_count,
            argc - 2);
    return 1;
  }
  for (size_t i = 0; i < expected_count; ++i) {
    if (strcmp(argv[i + 2], kQuoteCases[i].input) != 0) {
      fprintf(stderr, "FAIL: arg %zu: got [%s], want [%s]\n", i, argv[i + 2],
              kQuoteCases[i].input);
      return 1;
    }
  }
  return 0;
}

#ifdef _WIN32
static int run_roundtrip(const char *program) {
  size_t count = sizeof(kQuoteCases) / sizeof(kQuoteCases[0]);
  const char **child_argv =
      (const char **)malloc((count + 3) * sizeof(*child_argv));
  if (child_argv == NULL) {
    return 1;
  }
  child_argv[0] = program;
  child_argv[1] = "--verify-args";
  for (size_t i = 0; i < count; ++i) {
    child_argv[i + 2] = kQuoteCases[i].input;
  }
  child_argv[count + 2] = NULL;

  intptr_t status = win_spawnv(_P_WAIT, program, child_argv);
  free(child_argv);
  if (status != 0) {
    fprintf(stderr, "FAIL: %s returned %lld\n", program, (long long)status);
    return 1;
  }
  return 0;
}

static int test_header_parser_roundtrip(const char *self) {
  const char *header_parser = getenv("HEADER_PARSER_BIN");
  const char *tmp_dir = getenv("TEST_TMPDIR");
  char stamp_path[4096];
  snprintf(stamp_path, sizeof(stamp_path), "%s\\header_parser_stamp.txt",
           (tmp_dir && tmp_dir[0]) ? tmp_dir : ".");
  remove(stamp_path);

  if (header_parser == NULL || _putenv_s("PARSE_HEADER", stamp_path) != 0 ||
      _putenv_s("LLVM_CLANGXX", self) != 0) {
    return 1;
  }
  if (run_roundtrip(header_parser) != 0) {
    return 1;
  }

  FILE *stamp = fopen(stamp_path, "rb");
  if (stamp == NULL) {
    fprintf(stderr, "FAIL: header-parser did not touch %s\n", stamp_path);
    return 1;
  }
  fclose(stamp);
  return 0;
}
#endif

int main(int argc, char **argv) {
  if (argc >= 2 && strcmp(argv[1], "--verify-args") == 0) {
    return verify_received_args(argc, argv);
  }

  int failures = test_quote_arg();
#ifdef _WIN32
  failures += run_roundtrip(argv[0]);
  failures += test_header_parser_roundtrip(argv[0]);
#endif
  return failures == 0 ? 0 : 1;
}
