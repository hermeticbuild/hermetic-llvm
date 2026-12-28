#!/usr/bin/env bash
# Pin LLVM in the temporary Actions checkout and build the Stage 3 packages.
set -euo pipefail

# Resolve the version and checksum from the same archive Bazel will unpack.
commit="${1:?Expected an LLVM commit}"
distdir="${RUNNER_TEMP:?}/llvm-source"
mkdir -p "$distdir"
archive="$distdir/$commit.tar.gz"
url="https://github.com/llvm/llvm-project/archive/$commit.tar.gz"
curl -fsSL --retry 3 "$url" -o "$archive"
python3 - "$archive" "$url" "$commit" <<'PY'
import hashlib
import re
import sys
import tarfile
from pathlib import Path

archive, url, commit = sys.argv[1:]
prefix = f"llvm-project-{commit}"
with tarfile.open(archive) as source:
    cmake = source.extractfile(f"{prefix}/cmake/Modules/LLVMVersion.cmake").read().decode()
with open(archive, "rb") as source:
    sha256 = hashlib.file_digest(source, "sha256").hexdigest()

parts = dict(re.findall(r"set\(LLVM_VERSION_(MAJOR|MINOR|PATCH)\s+(\d+)\)", cmake))
version = ".".join(parts[key] for key in ("MAJOR", "MINOR", "PATCH"))
module = Path("MODULE.bazel")
text, count = re.subn(r'^LLVM_VERSION = "[^"]+"$', f'LLVM_VERSION = "{version}"', module.read_text(), flags=re.M)
if count != 1:
    raise SystemExit("Expected one LLVM_VERSION assignment in MODULE.bazel")
module.write_text(text + f'''
llvm.from_archive(
    urls = ["{url}"],
    sha256 = "{sha256}",
    strip_prefix = "{prefix}",
    default_patches = True,
)
''')
print(f"LLVM {version} at {commit}, SHA256 {sha256}")
PY

bazel \
  --bazelrc=".github/workflows/ci.bazelrc" \
  --host_jvm_args=-Xmx8g \
  build \
  --config=remote \
  --config=release \
  --discard_analysis_cache \
  --repo_env=BAZEL_MSVC_RUNTIME_VISUAL_STUDIO_EULA=1 \
  --repo_env=BAZEL_WINDOWS_SDK_EULA=1 \
  --remote_download_outputs=toplevel \
  --distdir="$distdir" \
  --lockfile_mode=off \
  //prebuilt/llvm:all

# Use the release archive names with the LLVM commit in place of a version.
mkdir artifacts
collect_archive() {
  cp "bazel-out/$1-opt/bin/prebuilt/llvm/$2.tar.zst" \
    "artifacts/llvm-toolchain-minimal-$commit-$3.tar.zst"
}

collect_archive linux_amd64_musl llvm_release linux-amd64-musl
collect_archive linux_arm64_musl llvm_release linux-arm64-musl
collect_archive macos_arm64 llvm_release darwin-arm64
collect_archive macos_amd64 llvm_release darwin-amd64
collect_archive windows_amd64 windows_llvm_release windows-amd64
collect_archive windows_arm64 windows_llvm_release windows-arm64
collect_archive windows_x86_64_msvc windows_msvc_llvm_release windows-amd64-msvc
collect_archive windows_aarch64_msvc windows_msvc_llvm_release windows-arm64-msvc
collect_archive linux_amd64_musl resource_dir_release resource-dir

(cd artifacts && sha256sum llvm-*.tar.zst > SHA256.txt)
