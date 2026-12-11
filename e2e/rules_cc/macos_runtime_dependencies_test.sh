#!/usr/bin/env bash
set -euo pipefail

helper_deps=$("$1" --needed-libs "$2")
asan_deps=$("$1" --needed-libs "$3")
if [[ "$helper_deps" == *Foundation.framework* || "$helper_deps" == *libc++* ]]; then
    echo "Unexpected dependency in the C helper: $helper_deps" >&2
    exit 1
fi
asan_header=$("$1" --file-header "$3")
if [[ "$asan_header" != *MH_APP_EXTENSION_SAFE* ]]; then
    echo "Darwin ASan must support application extensions" >&2
    exit 1
fi
if [[ "$asan_deps" == *Foundation.framework* || "$asan_deps" != */usr/lib/libc++.1.dylib* || "$asan_deps" != */usr/lib/libc++abi.dylib* ]]; then
    echo "Unexpected Darwin ASan dependencies: $asan_deps" >&2
    exit 1
fi
