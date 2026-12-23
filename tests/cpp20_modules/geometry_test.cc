#include <array>
#include <string_view>

import geometry;

static_assert(std::string_view(geometry_file) == geometry_builtin_file());

int main() { return squared_length({3, 4}) == 25 ? 0 : 1; }
