"""Exercise temporal profiles and command-line order selection."""

load("@with_cfg.bzl", "with_cfg")

visibility("private")

temporal_profile, _temporal_profile_internal = with_cfg(native.filegroup).set(
    Label("@llvm//config:fdo_instrumentation"),
    "ir_temporal",
).build()

ordered_binary, _ordered_binary_internal = with_cfg(native.filegroup).set(
    Label("@llvm//config:order_file"),
    Label(":supplied_order"),
).build()
