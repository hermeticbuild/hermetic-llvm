inline constexpr char system_header_file[] = __FILE__;
constexpr const char* header_initial_file() { return __builtin_FILE(); }

// A header found via -isystem can encounter #line before any pragma.
#line 42
constexpr const char* header_line_file() { return __builtin_FILE(); }

#pragma clang system_header
constexpr const char* system_header_builtin_file() { return __builtin_FILE(); }

#line 42
constexpr const char* system_header_line_file() { return __builtin_FILE(); }
