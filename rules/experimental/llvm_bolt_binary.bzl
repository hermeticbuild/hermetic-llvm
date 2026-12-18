"""Public entry point for llvm_bolt_binary."""

load("//rules/private/fdo:llvm_bolt_binary.bzl", _llvm_bolt_binary = "llvm_bolt_binary")

visibility("public")

llvm_bolt_binary = _llvm_bolt_binary
