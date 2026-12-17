#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>

#include "rules_cc/cc/runfiles/runfiles.h"

using rules_cc::cc::runfiles::Runfiles;

extern "C" __attribute__((noinline)) uint32_t uncommon(uint32_t x) {
  return x * 31 + 1;
}

extern "C" __attribute__((noinline)) uint32_t frequent(uint32_t x) {
  return x * 17 + 3;
}

extern "C" __attribute__((noinline)) uint32_t step(uint32_t x, unsigned i) {
  if ((i & 15) == 0)
    return uncommon(x);
  return frequent(x);
}

__attribute__((noinline)) static void raise_error(uint32_t value) {
  throw value;
}

static int read_number(const char *path) {
  FILE *f = fopen(path, "r");
  if (!f) {
    perror(path);
    exit(2);
  }
  int result;
  if (fscanf(f, "%d", &result) != 1)
    exit(3);
  fclose(f);
  return result;
}

int main(int argc, char **argv) {
  if (argc != 2)
    return 4;
  std::string error;
  std::unique_ptr<Runfiles> files(Runfiles::Create(argv[0], &error));
  if (!files) {
    fprintf(stderr, "runfiles: %s\n", error.c_str());
    return 5;
  }
  const int seed =
      read_number(files->Rlocation("_main/tests/bolt/seed.txt").c_str());
  if (seed != 13)
    return 6;
  bool timed = strcmp(argv[1], "bench") == 0;
  unsigned count = timed ? 12000000 : read_number(argv[1]);
  if (!timed) {
    const char *expected = getenv("EXPECTED_COUNT");
    if (!expected || strtoul(expected, nullptr, 10) != count)
      return 7;
  }
  auto start = std::chrono::steady_clock::now();
  uint32_t x = seed;
  for (unsigned i = 0; i < count; ++i)
    x = step(x, i);
  auto elapsed = std::chrono::steady_clock::now() - start;
  try {
    raise_error(x);
  } catch (uint32_t caught) {
    if (caught != x)
      return 8;
    printf("%u", x);
    if (timed)
      printf(" %lld",
             static_cast<long long>(
                 std::chrono::duration_cast<std::chrono::nanoseconds>(elapsed)
                     .count()));
    puts("");
    return 0;
  }
  return 9;
}
