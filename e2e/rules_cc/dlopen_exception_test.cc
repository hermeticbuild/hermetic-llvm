#include <dlfcn.h>

#include <cstdio>
#include <cstring>
#include <exception>

int main(int argc, char** argv) {
  void* plugin = argc == 2 ? dlopen(argv[1], RTLD_NOW) : nullptr;
  auto plugin_throw =
      plugin ? reinterpret_cast<void (*)()>(dlsym(plugin, "plugin_throw"))
             : nullptr;
  if (plugin_throw == nullptr) {
    std::fprintf(stderr, "cannot load plugin: %s\n", dlerror());
    return 1;
  }
  // The plugin has its own copy of the RTTI for std::runtime_error and its
  // bases, so this only matches if type_info compares by name.
  try {
    plugin_throw();
  } catch (const std::exception& e) {
    return std::strcmp(e.what(), "from plugin") == 0 ? 0 : 1;
  }
  return 1;
}
