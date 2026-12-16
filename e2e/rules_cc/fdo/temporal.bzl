"""Collect temporal traces from the ordinary FDO workload fixture."""

load("@with_cfg.bzl", "with_cfg")

visibility("private")

temporal_profile, _temporal_profile_internal = with_cfg(native.filegroup).set(
    Label("@llvm//config:fdo_instrumentation"),
    "ir_temporal",
).build()
