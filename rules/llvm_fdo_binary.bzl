"""Public entry point for llvm_fdo_binary."""

load("//rules/private/fdo:llvm_fdo_binary.bzl", _llvm_fdo_binary = "llvm_fdo_binary")

visibility("public")

llvm_fdo_binary = _llvm_fdo_binary
