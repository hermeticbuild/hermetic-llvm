// LLD misattributes unwind information for UBSan's function check on
// Darwin arm64: a thrown exception skips its handler and calls std::terminate.
// https://github.com/llvm/llvm-project/issues/224309
// This header is injected only for complete application builds selecting LLD.
// Check actual compiler features rather than assuming the build settings or
// ctx.features describe target-local flags. Runtime construction is separate.
#if defined(__clang__) && defined(__APPLE__) && defined(__aarch64__) && defined(__cplusplus)
#if __has_feature(function_sanitizer) && __has_feature(cxx_exceptions)
#error "UNSUPPORTED DARWIN SANITIZER CONFIGURATION: ld64.lld + UBSan's function check + C++ exceptions can silently skip catch handlers and abort (LLVM #224309). Use --@llvm//config:darwin_linker=apple (requires installed Apple linker), --features=no_exceptions, or --cxxopt=-fno-sanitize=function (reduces UBSan coverage). Set darwin_linker=apple so compilation and linking agree."
#endif
#endif
