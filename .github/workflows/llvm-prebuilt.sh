#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
cd "${REPO_ROOT}"

LLVM_VERSION=$(python3 - <<'PY'
import re
from pathlib import Path

match = re.search(r'^LLVM_VERSION\s*=\s*"([^"]+)"', Path("MODULE.bazel").read_text(), re.M)
if not match:
    raise SystemExit("Could not find LLVM_VERSION in MODULE.bazel")
print(match.group(1))
PY
)

BRANCH_NAME="${GITHUB_REF_NAME:-$(git rev-parse --abbrev-ref HEAD)}"
if [[ ! "${BRANCH_NAME}" =~ ^llvm- ]]; then
  echo "Branch name must start with 'llvm-' (got ${BRANCH_NAME})" >&2
  exit 1
fi

BRANCH_PAYLOAD="${BRANCH_NAME#llvm-}"
BASE_BRANCH_VERSION="${BRANCH_PAYLOAD%-*}"

if [[ "${BASE_BRANCH_VERSION}" != "${LLVM_VERSION}" ]]; then
  echo "Branch version '${BASE_BRANCH_VERSION}' does not match LLVM_VERSION '${LLVM_VERSION}'" >&2
  exit 1
fi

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
  //prebuilt/llvm:all

rm -rf release
mkdir -p release

PLATFORMS=(
  linux_amd64_musl linux-amd64-musl llvm_release
  linux_arm64_musl linux-arm64-musl llvm_release
  macos_arm64      darwin-arm64     llvm_release
  macos_amd64      darwin-amd64     llvm_release
  windows_amd64    windows-amd64    windows_llvm_release
  windows_arm64    windows-arm64    windows_llvm_release
  windows_x86_64_msvc windows-amd64-msvc windows_msvc_llvm_release
  windows_aarch64_msvc windows-arm64-msvc windows_msvc_llvm_release
)

for ((i=0; i<${#PLATFORMS[@]}; i+=3)); do
  platform_dir=${PLATFORMS[i]}
  archive_suffix=${PLATFORMS[i+1]}
  target_name=${PLATFORMS[i+2]}

  src="bazel-out/${platform_dir}-opt/bin/prebuilt/llvm/${target_name}.tar.zst"
  dest="release/llvm-toolchain-minimal-${LLVM_VERSION}-${archive_suffix}.tar.zst"

  if [[ ! -f "${src}" ]]; then
    echo "Expected archive not found at ${src}" >&2
    exit 1
  fi

  cp "${src}" "${dest}"
done

# Clang's resource directory, shared by every minimal archive, is also
# published on its own so toolchains can use one copy whose path does not
# depend on the execution platform.
resource_dir_src="bazel-out/linux_amd64_musl-opt/bin/prebuilt/llvm/resource_dir_release.tar.zst"
resource_dir_dest="release/llvm-toolchain-minimal-${LLVM_VERSION}-resource-dir.tar.zst"
if [[ ! -f "${resource_dir_src}" ]]; then
  echo "Expected archive not found at ${resource_dir_src}" >&2
  exit 1
fi
cp "${resource_dir_src}" "${resource_dir_dest}"

verify_dir="$(mktemp -d)"
trap 'rm -rf "${verify_dir}"' EXIT

mkdir "${verify_dir}/resource-dir"
tar --zstd -xf "${resource_dir_dest}" -C "${verify_dir}/resource-dir"
top_level="$(cd "${verify_dir}/resource-dir" && find . -mindepth 1 -maxdepth 3 -type d | sort | tr '\n' ' ')"
expected_top_level="./lib ./lib/clang ./lib/clang/${LLVM_VERSION%%.*} "
if [[ "${top_level}" != "${expected_top_level}" ]] ||
  [[ -n "$(cd "${verify_dir}/resource-dir" && find . -mindepth 1 -maxdepth 3 ! -type d)" ]]; then
  echo "${resource_dir_dest} must contain only lib/clang/${LLVM_VERSION%%.*}" >&2
  exit 1
fi

for archive in release/llvm-toolchain-minimal-"${LLVM_VERSION}"-*.tar.zst; do
  if [[ "${archive}" == "${resource_dir_dest}" ]]; then
    continue
  fi

  extracted="${verify_dir}/$(basename "${archive}" .tar.zst)"
  mkdir "${extracted}"
  tar --zstd -xf "${archive}" -C "${extracted}" lib/clang
  if ! diff -r "${verify_dir}/resource-dir/lib/clang" "${extracted}/lib/clang"; then
    echo "${archive} has a different lib/clang than ${resource_dir_dest}" >&2
    exit 1
  fi
done

(cd release && shasum -a 256 *.tar.zst > SHA256.txt)

if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
  echo "version=${LLVM_VERSION}" >> "${GITHUB_OUTPUT}"
fi
