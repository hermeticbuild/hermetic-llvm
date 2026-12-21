"""A cc_binary built with split DWARF, so that it has a .dwp output."""

load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@with_cfg.bzl", "with_cfg")

fission_cc_binary, _fission_cc_binary_internal = with_cfg(cc_binary).set(
    "compilation_mode",
    "dbg",
).set(
    "fission",
    ["dbg"],
).build()
