module;

#include <array>

export module geometry;

import math;

export constexpr char geometry_file[] = __FILE__;
export constexpr const char* geometry_builtin_file() { return __builtin_FILE(); }

export int squared_length(std::array<int, 2> point) {
  return square(point[0]) + square(point[1]);
}
