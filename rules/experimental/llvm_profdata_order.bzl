"""Public entry point for llvm_profdata_order."""

load("//rules/private/fdo:llvm_profdata_order.bzl", _llvm_profdata_order = "llvm_profdata_order")

visibility("public")

llvm_profdata_order = _llvm_profdata_order
