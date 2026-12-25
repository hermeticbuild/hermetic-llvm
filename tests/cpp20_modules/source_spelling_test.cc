#include <string_view>

import geometry;

static_assert(std::string_view(geometry_file) == geometry_builtin_file());
static_assert(geometry_logical_file_matches());

// The producer headers use lines 1 and 2. The importer maps both to a stub
// where the same offsets land on line 3.
static_assert(line_a() == 1);
static_assert(line_b() == 2);

constexpr std::string_view expected = system_header_file;
static_assert(expected == header_initial_file());
static_assert(expected == header_line_file());
static_assert(expected == system_header_builtin_file());
static_assert(expected == system_header_line_file());
