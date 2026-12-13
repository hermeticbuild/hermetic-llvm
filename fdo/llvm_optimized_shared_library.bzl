"""Public entry point for llvm_optimized_shared_library."""

load("//fdo/private:llvm_optimized_shared_library.bzl", _llvm_optimized_shared_library = "llvm_optimized_shared_library")

visibility("public")

llvm_optimized_shared_library = _llvm_optimized_shared_library
