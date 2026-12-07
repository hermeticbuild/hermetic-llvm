#!/usr/bin/env bash
# Build every declared GCC version locally, with bounded analysis per CPU/version.
# Cross binaries are inspected, never claimed as native execution coverage.
set -euo pipefail

if [[ $(uname -s) != Linux ]]; then
  echo 'Run this test on Linux; it executes only binaries matching the Linux host CPU.' >&2
  exit 2
fi
gcc_matrix_checkout=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
gcc_matrix_work=${1:?Usage: gcc_matrix_test.sh WORK_DIRECTORY [additional Bazel build options ...]}
shift
mkdir -p "$gcc_matrix_work"
gcc_matrix_work=$(cd "$gcc_matrix_work" && pwd)
gcc_matrix_run=$(mktemp -d "$gcc_matrix_work/gcc-matrix.XXXXXXXX")
gcc_matrix_host=$(uname -m)
case "$gcc_matrix_host" in
  aarch64|x86_64) ;;
  *) echo "Unsupported verification host: $gcc_matrix_host" >&2; exit 2 ;;
esac
export USE_BAZEL_VERSION=${USE_BAZEL_VERSION:-9.3.2}
export LC_ALL=C
cd "$gcc_matrix_checkout"
gcc_matrix_bazel=(bazelisk "--output_base=$gcc_matrix_work/output" --host_jvm_args=-Xmx3g)
# Local execution is mandatory even if the checkout or additional options name
# an rc configuration containing remote settings.
gcc_matrix_common=(
  --lockfile_mode=off --symlink_prefix=/ --jobs=4 --keep_going
  "$@"
  --remote_executor= --remote_cache= --bes_backend= --experimental_remote_downloader=
  --noremote_upload_local_results
  --extra_toolchains=//toolchain:all,//toolchain/bootstrap:all
  "--extra_execution_platforms=@llvm//platforms:linux_$gcc_matrix_host"
  --//config:runtime_allow_download=false
  --//config:runtimes_optimization_mode=optimized -c opt
)
sed -n '/^GCC_VERSIONS = \[/,/^\]/{s/^[[:space:]]*"\([^"]*\)",/\1/p;}' \
  3rd_party/gcc/version.bzl > "$gcc_matrix_run/versions.txt"
test -s "$gcc_matrix_run/versions.txt"
printf 'version,cpu,build,architecture,static_native,dynamic_native,loaded_library,cxx26_translation_units\n' > "$gcc_matrix_run/results.csv"
echo "GCC matrix evidence: $gcc_matrix_run"
gcc_matrix_failed=0
while IFS= read -r gcc_matrix_version; do
  [[ "$gcc_matrix_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || {
    echo "Unrecognized declared GCC version: $gcc_matrix_version" >&2; exit 2;
  }
  gcc_matrix_suffix=gcc_${gcc_matrix_version//./_}
  for gcc_matrix_cpu in aarch64 x86_64; do
    gcc_matrix_available=$(df -Pk "$gcc_matrix_work" | awk 'NR == 2 {print $4}')
    if (( gcc_matrix_available < 8 * 1024 * 1024 )); then
      echo "Stopping before $gcc_matrix_version/$gcc_matrix_cpu: less than 8 GiB disk space remains; preserve $gcc_matrix_run/results.csv and free inactive caches before continuing." >&2
      exit 2
    fi
    gcc_matrix_case=$gcc_matrix_version-$gcc_matrix_cpu
    gcc_matrix_prefix=//runtimes/libstdcxx/tests
    gcc_matrix_static=$gcc_matrix_prefix:toolchain_static_link_smoke_linux_${gcc_matrix_cpu}_$gcc_matrix_suffix
    gcc_matrix_dynamic=$gcc_matrix_prefix:toolchain_dynamic_link_smoke_linux_${gcc_matrix_cpu}_$gcc_matrix_suffix
    gcc_matrix_cxx26=$gcc_matrix_prefix:libstdcxx_cxx26_compile_linux_${gcc_matrix_cpu}_$gcc_matrix_suffix
    echo "$gcc_matrix_case: building static/shared link smoke and C++26 runtime sources"
    # A native platform is also compatible with Bazel's autodetected system
    # compiler. Do not mistake a host GCC build for hermetic LLVM verification,
    # even when that compiler happens to accept an older GCC's runtime sources.
    "${gcc_matrix_bazel[@]}" aquery "${gcc_matrix_common[@]}" \
      "mnemonic('CppCompile', deps(set($gcc_matrix_static $gcc_matrix_dynamic $gcc_matrix_cxx26)))" --output=text \
      > "$gcc_matrix_run/$gcc_matrix_case-compiler-actions.txt" 2> "$gcc_matrix_run/$gcc_matrix_case-compiler-query.log"
    if ! awk '/Command Line: \(exec / {count++; if ($4 !~ /^(external|bazel-out)\// || $4 !~ /\/(clang|clang\+\+|clang-cl)(\.exe)?$/) invalid = 1} END {exit (!count || invalid)}' \
      "$gcc_matrix_run/$gcc_matrix_case-compiler-actions.txt"; then
      echo "Refusing $gcc_matrix_case: compile actions do not all use hermetic Clang; see $gcc_matrix_run/$gcc_matrix_case-compiler-actions.txt" >&2
      exit 2
    fi
    if ! "${gcc_matrix_bazel[@]}" build "${gcc_matrix_common[@]}" \
      "$gcc_matrix_static" "$gcc_matrix_dynamic" "$gcc_matrix_cxx26" \
      > "$gcc_matrix_run/$gcc_matrix_case-build.log" 2>&1; then
      echo "$gcc_matrix_version,$gcc_matrix_cpu,FAIL,unverified,unverified,unverified,unverified,unverified" >> "$gcc_matrix_run/results.csv"
      gcc_matrix_failed=1
      continue
    fi
    gcc_matrix_exec=$("${gcc_matrix_bazel[@]}" info "${gcc_matrix_common[@]}" execution_root 2> "$gcc_matrix_run/$gcc_matrix_case-info.log")
    gcc_matrix_arch=PASS
    gcc_matrix_static_native=not_native
    gcc_matrix_dynamic_native=not_native
    gcc_matrix_loaded=not_native
    if [[ "$gcc_matrix_cpu" == "$gcc_matrix_host" ]]; then
      gcc_matrix_static_native=unverified
      gcc_matrix_dynamic_native=unverified
      gcc_matrix_loaded=unverified
    fi
    for gcc_matrix_linkage in static dynamic; do
      gcc_matrix_target=$gcc_matrix_prefix:toolchain_${gcc_matrix_linkage}_link_smoke_linux_${gcc_matrix_cpu}_$gcc_matrix_suffix
      "${gcc_matrix_bazel[@]}" cquery "${gcc_matrix_common[@]}" "$gcc_matrix_target" --output=files \
        > "$gcc_matrix_run/$gcc_matrix_case-$gcc_matrix_linkage-files.txt" \
        2> "$gcc_matrix_run/$gcc_matrix_case-$gcc_matrix_linkage-query.log"
      gcc_matrix_binary=$(awk '/\/toolchain_(static|dynamic)_link_smoke$/ {print}' "$gcc_matrix_run/$gcc_matrix_case-$gcc_matrix_linkage-files.txt")
      test -n "$gcc_matrix_binary"
      gcc_matrix_binary=$gcc_matrix_exec/$gcc_matrix_binary
      readelf --file-header "$gcc_matrix_binary" > "$gcc_matrix_run/$gcc_matrix_case-$gcc_matrix_linkage-elf.txt"
      case "$gcc_matrix_cpu" in
        aarch64) gcc_matrix_machine=AArch64 ;;
        x86_64) gcc_matrix_machine='Advanced Micro Devices X86-64' ;;
      esac
      if ! grep -q "Machine:.*$gcc_matrix_machine" "$gcc_matrix_run/$gcc_matrix_case-$gcc_matrix_linkage-elf.txt"; then
        gcc_matrix_arch=FAIL
        gcc_matrix_failed=1
        continue
      fi
      if [[ "$gcc_matrix_cpu" == "$gcc_matrix_host" ]]; then
        gcc_matrix_execution=PASS
        if ! "$gcc_matrix_binary" > "$gcc_matrix_run/$gcc_matrix_case-$gcc_matrix_linkage-run.txt" 2>&1 \
          || [[ $(< "$gcc_matrix_run/$gcc_matrix_case-$gcc_matrix_linkage-run.txt") != 42 ]]; then
          gcc_matrix_execution=FAIL
          gcc_matrix_failed=1
        fi
        if [[ "$gcc_matrix_linkage" == static ]]; then
          gcc_matrix_static_native=$gcc_matrix_execution
        else
          gcc_matrix_dynamic_native=$gcc_matrix_execution
          "${gcc_matrix_bazel[@]}" cquery "${gcc_matrix_common[@]}" \
            "filter('runtimes/libstdcxx:libstdcxx_shared_soname$', deps($gcc_matrix_dynamic))" --output=files \
            > "$gcc_matrix_run/$gcc_matrix_case-library-files.txt" 2> "$gcc_matrix_run/$gcc_matrix_case-library-query.log"
          gcc_matrix_expected=$(awk '/\/libstdc\+\+\.so\.6$/ {print}' "$gcc_matrix_run/$gcc_matrix_case-library-files.txt")
          # Compare the executable's configured toolchain dependency, not a
          # separately configured query of the same public facade. Also prove
          # that it came from this GCC source version, not another runtime.
          case "$gcc_matrix_expected" in
            *gcc_${gcc_matrix_version//./_}/libstdc++.so.6) ;;
            *) echo "Unexpected GNU runtime for $gcc_matrix_case: $gcc_matrix_expected" >&2; exit 2 ;;
          esac
          LD_TRACE_LOADED_OBJECTS=1 "$gcc_matrix_binary" > "$gcc_matrix_run/$gcc_matrix_case-loader.txt"
          gcc_matrix_actual=$(awk '$1 == "libstdc++.so.6" && $2 == "=>" {print $3}' "$gcc_matrix_run/$gcc_matrix_case-loader.txt")
          gcc_matrix_loaded=PASS
          if [[ -z "$gcc_matrix_expected" || -z "$gcc_matrix_actual" ]] \
            || ! cmp -s "$gcc_matrix_exec/$gcc_matrix_expected" "$gcc_matrix_actual"; then
            gcc_matrix_loaded=FAIL
            gcc_matrix_failed=1
          fi
        fi
      fi
    done
    "${gcc_matrix_bazel[@]}" aquery "${gcc_matrix_common[@]}" \
      "mnemonic('CppCompile', deps($gcc_matrix_cxx26))" --output=text \
      > "$gcc_matrix_run/$gcc_matrix_case-cxx26-actions.txt" 2> "$gcc_matrix_run/$gcc_matrix_case-cxx26-query.log"
    # Older GCC releases may have no C++26 runtime translation units. Record
    # the actual count rather than presenting an empty target as compiled code.
    gcc_matrix_cxx26_count=$(grep -c -- '-std=gnu++26' "$gcc_matrix_run/$gcc_matrix_case-cxx26-actions.txt" || true)
    echo "$gcc_matrix_version,$gcc_matrix_cpu,PASS,$gcc_matrix_arch,$gcc_matrix_static_native,$gcc_matrix_dynamic_native,$gcc_matrix_loaded,$gcc_matrix_cxx26_count" >> "$gcc_matrix_run/results.csv"
    echo "$gcc_matrix_case: build=PASS architecture=$gcc_matrix_arch native execution=$gcc_matrix_dynamic_native loaded library=$gcc_matrix_loaded C++26 TUs=$gcc_matrix_cxx26_count"
  done
done < "$gcc_matrix_run/versions.txt"
echo "Full results: $gcc_matrix_run/results.csv"
exit "$gcc_matrix_failed"
