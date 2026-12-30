"""Public entry point for llvm_bolt_profile."""

load("//rules/private/fdo:llvm_bolt_profile.bzl", _llvm_bolt_profile = "llvm_bolt_profile")

visibility("public")

llvm_bolt_profile = _llvm_bolt_profile
