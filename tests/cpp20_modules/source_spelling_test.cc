#include <string_view>

import geometry;

static_assert(std::string_view(geometry_file) == geometry_builtin_file());
static_assert(geometry_logical_file_matches());

constexpr std::string_view expected = system_header_file;
static_assert(expected == header_initial_file());
static_assert(expected == header_line_file());
static_assert(expected == system_header_builtin_file());
static_assert(expected == system_header_line_file());
