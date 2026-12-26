#include <stdbool.h>
#include <stddef.h>

size_t compile_in_link_probe(bool b) { return b ? sizeof(max_align_t) : 0; }
