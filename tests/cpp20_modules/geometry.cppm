module;

#include <array>

export module geometry;

import math;

export int squared_length(std::array<int, 2> point) {
  return square(point[0]) + square(point[1]);
}
