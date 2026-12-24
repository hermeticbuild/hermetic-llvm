#include <array>
#include <string_view>

import geometry;

static_assert(std::string_view(geometry_file) == geometry_builtin_file());
static_assert(std::string_view(system_header_file) ==
              system_header_builtin_file());
static_assert(geometry_logical_file_matches());

int main() { return squared_length({3, 4}) == 25 ? 0 : 1; }
