#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <fstream>

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size);
extern "C" int LLVMFuzzerRunDriver(int *argc, char ***argv,
                                   int (*callback)(const uint8_t *data, size_t size));

int main(int argc, char **argv) {
    if (const char *marker_path = std::getenv("CUSTOM_MAIN_MARKER")) {
        std::ofstream(marker_path) << "custom main";
    }
    return LLVMFuzzerRunDriver(&argc, &argv, LLVMFuzzerTestOneInput);
}
