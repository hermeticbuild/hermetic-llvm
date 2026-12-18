"""Public entry point for llvm_workload."""

load("//rules/private/fdo:llvm_workload.bzl", _llvm_workload = "llvm_workload")

visibility("public")

llvm_workload = _llvm_workload
