#include <stdexcept>

extern "C" void plugin_throw() { throw std::runtime_error("from plugin"); }
