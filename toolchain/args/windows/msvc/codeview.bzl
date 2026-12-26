"""CodeView flags for applications and source-built runtimes."""

# Omit /Fo from S_OBJNAME. clang-cl rejects -object-file-name under
# /WX when CodeView is disabled, so always pair it with /Z7.
MSVC_DEBUG_INFO = [
    "/Z7",
    "/clang:-object-file-name=-",
]
