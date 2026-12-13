"""Public entry point for llvm_optimized_binary."""

load("//fdo/private:llvm_optimized_binary.bzl", _llvm_optimized_binary = "llvm_optimized_binary")

visibility("public")

llvm_optimized_binary = _llvm_optimized_binary
