"""Public entry point for llvm_fdo_shared_library."""

load("//rules/private/fdo:llvm_fdo_shared_library.bzl", _llvm_fdo_shared_library = "llvm_fdo_shared_library")

visibility("public")

llvm_fdo_shared_library = _llvm_fdo_shared_library
