#!/usr/bin/env bash
# Native source-runtime integration; no catalog, archive producer or download.
set -euo pipefail

cd "$(dirname "$0")"
if [[ "$(uname -s)" != Linux ]]; then
  echo "This verification needs a native Linux host." >&2
  exit 1
fi
case "$(uname -m)" in
  x86_64) cpu=x86_64 ;;
  aarch64|arm64) cpu=aarch64 ;;
  *) echo "Only native x86_64 and aarch64 are supported." >&2; exit 1 ;;
esac
command -v readelf >/dev/null
work="${1:-$(mktemp -d "${TMPDIR:-/tmp}/hermetic-musl-source.XXXXXXXX")}"
mkdir -p "$work"
work="$(cd "$work" && pwd)"
echo "Retaining verification outputs in $work"
export USE_BAZEL_VERSION="${USE_BAZEL_VERSION:-9.3.2}"
bazel=(bazelisk --batch --ignore_all_rc_files "--host_jvm_args=-Xmx${JVM_HEAP:-4g}" "--output_base=$work/output")
common=(--lockfile_mode=off "--jobs=${JOBS:-8}" --remote_executor= --remote_cache= --bes_backend= --symlink_prefix=/
  "--extra_execution_platforms=@llvm//platforms:linux_$cpu")

run_bazel() {
  local command="$1"
  shift
  if ! "${bazel[@]}" "$command" "${common[@]}" "$@" 2>"$work/current-bazel.log"; then
    tail -n 100 "$work/current-bazel.log" >&2
    return 1
  fi
}

for library in libcxx libstdcxx; do
  for variant in ordinary msan; do
    deployment="$work/$library/$variant"
    mkdir -p "$deployment"
    loader="$deployment/ld-musl-$cpu.so.1"
    flags=("--platforms=//:musl_${cpu}_${library}" -c opt --@llvm//config:musl_linkage=dynamic
      "--@llvm//config:musl_dynamic_linker=$loader" "--@llvm//config:msan=$([[ $variant == msan ]] && echo true || echo false)")
    # Exercise archive inputs as well as --start-lib object groups.
    if [[ "$variant" == ordinary ]]; then
      flags+=(--nostart_end_lib)
    fi
    programs=("musl_${library}_runtime_test" "musl_${library}_shared_clean")
    if [[ "$variant" == msan ]]; then
      programs+=("musl_${library}_static_fault" "musl_${library}_shared_fault")
    fi
    targets=()
    for program in "${programs[@]}"; do targets+=("//:$program"); done
    static_targets=()
    if [[ $library == libcxx && $variant == ordinary ]]; then
      static_targets+=(//:main_fully_static)
      if [[ $cpu == x86_64 ]]; then
        static_targets+=(//:freestanding_test)
      fi
    fi
    run_bazel build "${flags[@]}" "${targets[@]}" "${static_targets[@]}" @llvm//runtimes/musl:musl_libc.so >"$deployment/build.txt"
    execution_root="$(run_bazel info "${flags[@]}" execution_root)"
    for target in "${static_targets[@]}"; do
      binary="$(run_bazel cquery "${flags[@]}" "$target" --output=files)"
      binary="$execution_root/$binary"
      readelf --program-headers --wide "$binary" >"$deployment/${target#//:}.elf.txt"
      if grep -F INTERP "$deployment/${target#//:}.elf.txt"; then
        echo "Unexpected interpreter for $target" >&2
        exit 1
      fi
      env -u LD_LIBRARY_PATH -u LD_PRELOAD PATH= "$binary"
    done
    runtime="$(run_bazel cquery "${flags[@]}" @llvm//runtimes/musl:musl_libc.so --output=files)"
    cp -fp "$execution_root/$runtime" "$loader"
    [[ -x "$loader" ]]
    for program in "${programs[@]}"; do
      binary="$(run_bazel cquery "${flags[@]}" "//:$program" --output=files)"
      binary="$execution_root/$binary"
      readelf --program-headers --wide "$binary" >"$deployment/$program.elf.txt"
      # shellcheck disable=SC2016
      if readelf --dynamic "$binary" | grep -F '$EXEC_ORIGIN'; then
        # shellcheck disable=SC2016
        echo 'musl cannot expand the Google-internal $EXEC_ORIGIN token.' >&2
        exit 1
      fi
      grep -F "Requesting program interpreter: $loader]" "$deployment/$program.elf.txt"
      if readelf --version-info "$binary" | grep -q GLIBC_; then
        echo "Unexpected glibc dependency: $program" >&2
        exit 1
      fi
      env -u LD_LIBRARY_PATH -u LD_PRELOAD PATH= "$loader" --list "$binary" >"$deployment/$program.loader.txt"
      if grep -E 'libc\.so\.6|ld-linux' "$deployment/$program.loader.txt"; then
        echo "Unexpected glibc loader/library: $program" >&2
        exit 1
      fi
      if [[ "$program" == *shared_* ]]; then
        soname=libc++.so.1
        [[ "$library" != libstdcxx ]] || soname=libstdc++.so.6
        loaded="$(awk -v soname="$soname" '$1 == soname && $2 == "=>" {
          path = substr($0, index($0, "=>") + 2)
          sub(/^[[:space:]]+/, "", path)
          sub(/[[:space:]]+\(0x[[:xdigit:]]+\)[[:space:]]*$/, "", path)
          print path
        }' "$deployment/$program.loader.txt")"
        expected="$(run_bazel cquery "${flags[@]}" "@llvm//runtimes/$library:$library.shared" --output=files)"
        cmp -- "$loaded" "$execution_root/$expected"
      fi
      # No startup retries and no external symbolizer: execute the actual ELF
      # interpreter and require either clean success or the expected MSan fault.
      status=0
      env -u LD_LIBRARY_PATH -u LD_PRELOAD PATH= \
        MSAN_OPTIONS=exit_code=86:symbolize=1:external_symbolizer_path=:allow_addr2line=0 \
        "$binary" >"$deployment/$program.stdout" 2>"$deployment/$program.stderr" || status=$?
      if [[ "$program" == *_fault ]]; then
        if [[ "$status" != 86 ]]; then
          echo "$program: expected MSan exit 86, got $status" >&2
          cat "$deployment/$program.stderr" >&2
          exit 1
        fi
        grep -F 'MemorySanitizer: use-of-uninitialized-value' "$deployment/$program.stderr"
        grep -E 'msan_fail\.cc:[0-9]+' "$deployment/$program.stderr"
      elif [[ "$status" != 0 ]]; then
        cat "$deployment/$program.stderr" >&2
        exit "$status"
      fi
      printf '%s/%s/%s: verified (exit %s)\n' "$library" "$variant" "$program" "$status"
    done
  done
done
echo 'All 12 native dynamic-musl source-runtime checks passed.'
