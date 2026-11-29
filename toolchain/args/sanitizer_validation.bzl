"""Reject sanitizer/libc combinations the application toolchain cannot link."""

def _msan_static_libc_validation_impl(ctx):
    if ctx.attr.static_libc:
        fail("UNSUPPORTED MSAN CONFIGURATION: static musl libc cannot be used with MemorySanitizer. Neither -static nor -static-pie is supported. Select --@llvm//config:musl_linkage=dynamic (host_musl_linkage for execution tools) and deploy the matching musl loader, or use a glibc target. C++ libraries may still be linked statically.")
    return [DefaultInfo()]

# Referenced only by the selected MSan application arguments. Runtime-building
# stages must remain able to compile instrumented C++ archives independently.
msan_static_libc_validation = rule(
    implementation = _msan_static_libc_validation_impl,
    attrs = {"static_libc": attr.bool(mandatory = True)},
)
