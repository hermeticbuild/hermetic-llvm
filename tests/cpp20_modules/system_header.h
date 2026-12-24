#pragma clang system_header

inline constexpr char system_header_file[] = __FILE__;
constexpr const char* system_header_builtin_file() { return __builtin_FILE(); }
