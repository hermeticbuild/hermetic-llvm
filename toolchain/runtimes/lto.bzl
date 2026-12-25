"""Keep private full-LTO inputs as raw bitcode."""

visibility("private")

_LTO_FEATURES = ["thin_lto", "fat_lto_objects", "fat_lto_link"]

def raw_bitcode_features(features):
    """Disable toolchain LTO modes so the symbolizer's -flto controls codegen."""
    return [f for f in features if f.lstrip("-") not in _LTO_FEATURES] + [
        "-" + f
        for f in _LTO_FEATURES
    ]
