#include <sstream>
#include <stdexcept>

int main() {
    std::istringstream input("42");
    int value;
    // The library initializes value; its instrumentation must update MSan's shadow.
    input >> value;
    if (value != 42) return 1;
    // An embedded sanitizer symbolizer must not hijack the application's
    // exception personality, especially when the application uses libstdc++.
    try {
        throw std::runtime_error("MSan exception test");
    } catch (const std::exception&) {
        return 0;
    }
    return 2;
}
