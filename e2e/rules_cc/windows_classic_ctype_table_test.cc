// Checks libc++'s classic ctype table on the default (MinGW) Windows target.
// windows_msvc_behavior.cc runs the same check for the MSVC ABI.

#include "windows_classic_ctype_table_check.h"

int main() { return windows_classic_ctype_table_check::Run() ? 0 : 1; }
