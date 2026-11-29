"""Reject sanitizer/libc combinations the application toolchain cannot link."""

def _msan_static_libc_validation_impl(ctx):
    if ctx.attr.static_libc:
        fail("UNSUPPORTED MSAN CONFIGURATION: musl applications are currently fully static. MemorySanitizer requires a dynamically linked libc; neither -static nor -static-pie is supported. Use a glibc target for MSan. Static C++ libraries with dynamic glibc remain supported.")
    return [DefaultInfo()]

# Referenced only by the selected MSan application arguments. Runtime-building
# stages must remain able to compile instrumented C++ archives independently.
msan_static_libc_validation = rule(
    implementation = _msan_static_libc_validation_impl,
    attrs = {"static_libc": attr.bool(mandatory = True)},
)
