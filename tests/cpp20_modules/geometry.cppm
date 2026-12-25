module;

#include <array>

#include "line_a.h"
#include "line_b.h"
#include "system_header.h"

export module geometry;

import math;

export using ::line_a;
export using ::line_b;
export using ::system_header_file;
export using ::header_initial_file;
export using ::header_line_file;
export using ::system_header_builtin_file;
export using ::system_header_line_file;

export constexpr char geometry_file[] = __FILE__;
export constexpr const char* geometry_builtin_file() { return __builtin_FILE(); }

export int squared_length(std::array<int, 2> point) {
  return square(point[0]) + square(point[1]);
}

// A logical name is verbatim text: preserve both the dot component and backslash.
#line 1 "gen/./src\\parser.y"
export constexpr bool geometry_logical_file_matches() {
  return __builtin_strcmp(__FILE__, __builtin_FILE()) == 0;
}
static_assert(geometry_logical_file_matches());
