"""Public entry point for llvm_fdo_profile."""

load("//rules/private/fdo:llvm_fdo_profile.bzl", _llvm_fdo_profile = "llvm_fdo_profile")

visibility("public")

llvm_fdo_profile = _llvm_fdo_profile
