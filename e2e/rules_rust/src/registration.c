// Register at load time without exporting a symbol that Rust needs to resolve.
#include <stdlib.h>

__attribute__((constructor)) static void register_plugin(void) {
    setenv("NATIVE_PLUGIN_LOADED", "yes", 1);
}
