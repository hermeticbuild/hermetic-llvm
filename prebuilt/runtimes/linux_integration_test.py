#!/usr/bin/env python3
"""Build real Linux C++/sanitizer bundles, download them and execute consumers.

No GitHub uploads. Run outside the Bazel sandbox; needs Linux and Bazelisk.
The default matrix covers both C++ libraries, all three compilation modes,
both runtime policies, and unsanitized/ASan/MSan/UBSan binaries. Filters are repeatable.
"""

import argparse
import functools
import hashlib
import http.server
import itertools
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import tempfile
import threading

from produce import merge_catalogs, stage_archive
from execute import execute


def run(checkout, root, version, libraries, variants, modes, policies, verify_custom=False, msan_startup_attempts=1, bazel_options=(), with_ubsan=False, glibc_version="2.28"):
    if version not in json.loads((checkout / "llvm_versions.json").read_text()):
        raise ValueError(f"Not an indexed LLVM release: {version}")
    if (root / "MODULE.bazel").exists() and not (root / "MODULE.bazel").read_text().startswith('module(name = "runtime_linux_consumer")'):
        raise ValueError(f"Refusing to overwrite another workspace: {root}")
    root.mkdir(parents=True, exist_ok=True)
    cpu = {"arm64": "aarch64", "aarch64": "aarch64", "x86_64": "x86_64"}[platform.machine()]
    gcc = re.search(r'DEFAULT_GCC_VERSION = "([^"]+)"', (checkout / "3rd_party/gcc/version.bzl").read_text())[1]
    (root / "MODULE.bazel").write_text(f'''module(name = "runtime_linux_consumer")
bazel_dep(name = "llvm", version = "0.0.0")
bazel_dep(name = "rules_cc", version = "0.2.28")
bazel_dep(name = "platforms", version = "1.1.0")
local_path_override(module_name = "llvm", path = {str(checkout)!r})
llvm = use_extension("@llvm//extensions:llvm.bzl", "llvm")
llvm.version(llvm_version = {version!r})
use_repo(llvm, "llvm-project")
prebuilts = use_extension("@llvm//extensions:runtime_prebuilts.bzl", "runtime_prebuilts")
prebuilts.index(file = "//:catalog.json", inherit = False)
use_repo(prebuilts, "runtime_prebuilts")
toolchains = use_extension("@llvm//extensions:toolchain.bzl", "toolchain")
use_repo(toolchains, "llvm_toolchains")
register_toolchains("@llvm_toolchains//:all")
''')
    # Exec tools publish 2.28 archives too, so that is not a missing baseline
    # when positively testing a 2.17 target. Keep the negative selector absent.
    mismatch_glibc = "2.17" if glibc_version != "2.17" else "2.18"
    (root / "BUILD.bazel").write_text(f'''load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@llvm//runtimes/prebuilt:profile.bzl", "runtime_profile")
load("@llvm//prebuilt/runtimes:execution_test.bzl", "execution_probe", "shared_provider_probe")
exports_files(["catalog.json"])
runtime_profile(name = "tuned", copts = ["-O1", "-g", "-mtune=generic"], cxxopts = ["-DRUNTIME_CXX_PROFILE=1"], conlyopts = ["-DRUNTIME_C_PROFILE=1"], linkopts = ["-Wl,--build-id=sha1"], visibility = ["//visibility:public"])
platform(name = "libcxx", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:gnu.{glibc_version}", "@llvm//constraints/cxxstdlib:libcxx"])
platform(name = "libstdcxx", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:gnu.{glibc_version}", "@llvm//constraints/cxxstdlib:libstdcxx.{gcc}"])
platform(name = "libcxx_mismatch_glibc", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:gnu.{mismatch_glibc}", "@llvm//constraints/cxxstdlib:libcxx"])
platform(name = "libstdcxx_mismatch_glibc", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:gnu.{mismatch_glibc}", "@llvm//constraints/cxxstdlib:libstdcxx.{gcc}"])
cc_binary(name = "clean", srcs = ["clean.cc"])
cc_binary(name = "clean_dynamic", srcs = ["clean.cc"], linkstatic = False)
# Keep application debug information for the symbolization regression without
# changing the selected runtime build profile or its optimization policy.
cc_binary(name = "fault", srcs = ["fault.cc"], copts = ["-g"], features = ["-strip_debug_symbols"])
cc_binary(name = "ubfault", srcs = ["ubfault.cc"], copts = ["-g"], features = ["-strip_debug_symbols"])
execution_probe(name = "execution_probe", tool = ":clean")
shared_provider_probe(name = "shared_provider_probe", library = select({{"@llvm//constraints/cxxstdlib:libstdcxx": "@llvm//runtimes/libstdcxx:libstdcxx.shared", "//conditions:default": "@llvm//runtimes/libcxx:libcxx.shared"}}))
''')
    (root / "clean.cc").write_text('''#include <cstdio>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>
int main() {
  std::istringstream input("42");
  int initialized_by_library;
  input >> initialized_by_library;
  if (initialized_by_library != 42) return 3;
  std::vector<std::string> values = {"runtime", "catalog"};
  std::map<std::string, int> counts;
  for (const auto& value : values) counts[value]++;
  try { throw std::runtime_error(values.at(0)); }
  catch (const std::exception& error) { if (std::string(error.what()) != "runtime") return 1; }
  if (counts["catalog"] != 1) return 2;
#ifdef _LIBCPP_VERSION
  std::puts("libc++");
#else
  std::puts("libstdc++");
#endif
}
''')
    (root / "fault.cc").write_text('''#include <cstdlib>
#include <string>
#include <vector>
// Keep the allocation size opaque to UBSan's object-size checks so combined
// ASan+UBSan still demonstrates the intended ASan diagnostic in this function.
__attribute__((noinline)) int read_memory(const volatile int* memory, int offset) {
  return memory[offset];
}
int main(int argc, char**) {
  int* memory = static_cast<int*>(std::malloc(sizeof(int)));
#if __has_feature(memory_sanitizer)
  volatile int value = read_memory(memory, 0);
#elif __has_feature(undefined_behavior_sanitizer) && !__has_feature(address_sanitizer)
  volatile int maximum = 2147483647;
  volatile int value = maximum + 1;
#else
  // Preserve the heap load itself at -O2, not just a volatile destination.
  volatile int value = read_memory(memory, argc);
#endif
  std::vector<std::string> values = {"runtime"};
  std::free(memory);
  return value + static_cast<int>(values.size());
}
''')
    (root / "ubfault.cc").write_text('''int main() {
  volatile int maximum = 2147483647;
  return maximum + 1;
}
''')
    index_path = root / "catalog.json"
    entries = []
    release_entries = []
    index_path.write_text(json.dumps({"schema_version": 1, "archives": entries}))
    published = root / "published"
    published.mkdir(exist_ok=True)
    output = root / "output"

    def bazel(command, *args, success=True):
        invocation = ["bazelisk", f"--output_base={output}", "--host_jvm_args=-Xmx3g", command,
                      "--lockfile_mode=off", "--remote_cache=", "--bes_backend=",
                      "--experimental_remote_downloader=", "--symlink_prefix=/", "--jobs=8",
                      f"--extra_execution_platforms=@llvm//platforms:linux_{cpu}", *bazel_options, *args]
        progress = root / "current-bazel.log"
        with progress.open("w") as stream:
            result = subprocess.run(invocation, cwd=root, text=True, stdout=subprocess.PIPE, stderr=stream,
                                    env=dict(os.environ, USE_BAZEL_VERSION="9.3.2"))
        diagnostic = progress.read_text() + result.stdout
        (root / "last-bazel.log").write_text(diagnostic)
        if (result.returncode == 0) != success:
            raise AssertionError(f"{invocation!r}\n{diagnostic}")
        return result.stdout if success else diagnostic

    def stage(flags, bundles, release=True):
        nonlocal entries, release_entries
        source = "--@llvm//config:runtime_allow_download=false"
        bazel("build", source, *flags, *bundles)
        files = bazel("cquery", source, *flags, "set(" + " ".join(bundles) + ")", "--output=files")
        added = []
        for filename in files.splitlines():
            if filename.endswith(".tar.gz.json"):
                destination = published if release else published / "custom"
                destination.mkdir(exist_ok=True)
                entry = stage_archive(output / "execroot/_main" / filename, destination)
                if release:
                    release_entries = merge_catalogs({"schema_version": 1, "archives": release_entries},
                                                      {"schema_version": 1, "archives": [dict(entry)]})["archives"]
                entry["url"] = f"http://127.0.0.1:{server.server_port}/" + ("" if release else "custom/") + entry["url"].rsplit("/", 1)[1]
                added.append(entry)
        assert len(added) == len(bundles), files
        entries = merge_catalogs({"schema_version": 1, "archives": entries},
                                   {"schema_version": 1, "archives": added})["archives"]
        index_path.write_text(json.dumps({"schema_version": 1, "archives": entries}))

    class Handler(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *_args):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=published))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    strict = "--@llvm//config:runtime_allow_source_fallback=false"
    bundles = ["@llvm//prebuilt/runtimes:compiler_rt_linux", "@llvm//prebuilt/runtimes:cxxstdlib_linux"]
    crt_objects = ["@llvm//runtimes/compiler-rt:clang_rt." + name + ".object" for name in ["crtbegin", "crtend"]]
    # An empty external_symbolizer_path explicitly disables external tools in
    # LLVM's common sanitizer flags. The archive must carry the internal one.
    symbolizer_options = "symbolize=1:external_symbolizer_path=:allow_addr2line=0"
    consumer_env = dict(os.environ, PATH="",
                        ASAN_OPTIONS="detect_leaks=0:" + symbolizer_options,
                        MSAN_OPTIONS="exit_code=86:" + symbolizer_options,
                        UBSAN_OPTIONS="halt_on_error=1:" + symbolizer_options)
    report = []
    try:
        for library, variant, mode, policy in itertools.product(libraries, variants, modes, policies):
            instrumentation = variant + "+ubsan" if with_ubsan and variant != "ubsan" else variant
            case = f"{version}/{cpu}/glibc-{glibc_version}/{library}/{instrumentation}/{mode}/{policy}"
            print(f"{case}: source build and publication", flush=True)
            flags = [f"--platforms=//:{library}", "-c", mode,
                     f"--@llvm//config:runtimes_optimization_mode={policy}"]
            if variant != "default":
                flags.append(f"--@llvm//config:{variant}=true")
            if with_ubsan:
                flags.append("--@llvm//config:ubsan=true")
            facade = "@llvm//runtimes/" + ("libcxx:libcxx.static" if library == "libcxx" else "libstdcxx:libstdcxx.static")
            source_actions = json.loads(bazel("aquery", "--@llvm//config:runtime_allow_download=false", *flags,
                                             f"mnemonic('CppCompile', deps({facade}))", "--output=jsonproto"))
            library_actions = [action["arguments"] for action in source_actions.get("actions", [])
                               if any("/libstdc++-v3/" in arg or "/libcxx/src/" in arg
                                      for arg in action.get("arguments", []))]
            assert library_actions, source_actions
            generated_directories = set()
            for arguments in library_actions:
                assert any(arg.startswith("-ffile-prefix-map=") and arg.endswith("=generated")
                           for arg in arguments), arguments
                if library == "libstdcxx":
                    for argument in arguments:
                        if "headers_include_search_directory" in argument or "libstdcxx_generated" in argument:
                            generated = re.search(r"bazel-out/[^/]+/bin(?=/)", argument)
                            if generated:
                                generated_directories.add(generated[0])
                                assert "-ffile-prefix-map=" + generated[0] + "=generated" in arguments, arguments
                if variant in ["asan", "msan"]:
                    assert "-fsanitize=" + {"asan": "address", "msan": "memory"}[variant] in arguments, arguments
                if policy == "debug":
                    assert "-g" in arguments and "-O0" in arguments, arguments
                    levels = [arg for arg in arguments if re.fullmatch(r"-O(?:[0-3sgz]|fast)", arg)]
                    assert levels[-1] == "-O0" and "-DNDEBUG" not in arguments, arguments
                else:
                    assert "-O2" in arguments and "-DNDEBUG" in arguments, arguments
            if library == "libstdcxx":
                assert generated_directories, "No generated GNU C++ source/header paths found"
            if library == "libcxx" and variant in ["asan", "msan"]:
                abi_actions = json.loads(bazel("aquery", "--@llvm//config:runtime_allow_download=false", *flags,
                    "mnemonic('CppCompile', deps(set(@llvm//runtimes/libcxx:libcxxabi.static @llvm//runtimes/libcxx:libcxxabi.shared)))", "--output=jsonproto"))
                public_abi_arguments = [action["arguments"] for action in abi_actions.get("actions", [])
                    if any("/libcxxabi/src/" in argument for argument in action.get("arguments", []))
                    and "-D_LIBCPP_ABI_NAMESPACE=__InternalSymbolizer" not in action.get("arguments", [])]
                assert public_abi_arguments, "No public libc++abi compile actions found"
                for arguments in public_abi_arguments:
                    assert "-fsanitize=" + {"asan": "address", "msan": "memory"}[variant] in arguments, arguments
            if cpu == "aarch64":
                assembly_actions = json.loads(bazel("aquery", "--@llvm//config:runtime_allow_download=false", *flags,
                                                   "mnemonic('CppCompile', deps(@llvm//runtimes/compiler-rt:clang_rt.builtins.static))",
                                                   "--output=jsonproto"))
                generated_assembly = [action["arguments"] for action in assembly_actions.get("actions", [])
                                      if any("/lse_" in arg and arg.endswith(".S") and not arg.startswith("-")
                                             for arg in action.get("arguments", []))]
                assert generated_assembly, "No generated AArch64 assembly compile actions found"
                for arguments in generated_assembly:
                    source_file = next(arg for arg in arguments if "/lse_" in arg and arg.endswith(".S") and not arg.startswith("-"))
                    bin_directory = source_file.split("/bin/", 1)[0] + "/bin"
                    assert "-ffile-prefix-map=" + bin_directory + "=generated" in arguments, arguments
            # Actual cfg=exec produces the correct host platform, host sanitizer
            # flags, optimization and native-option profile, not a simulation.
            stage(flags, bundles + [bundle + "_execution" for bundle in bundles])
            selected = bazel("cquery", strict, *flags, facade, "--output=files")
            assert "runtime_archive_" in selected, selected
            unchanged = bazel("cquery", strict, *flags, "--copt=-DAPPLICATION_ONLY", "--cxxopt=-O0",
                              "--conlyopt=-DAPPLICATION_C_ONLY", "--linkopt=-Wl,--as-needed", facade, "--output=files")
            assert unchanged == selected, (selected, unchanged)
            actions = bazel("aquery", strict, *flags, f"mnemonic('CppCompile', deps({facade}))", "--output=text")
            assert "Mnemonic: CppCompile" not in actions, actions
            # Both real executable behavior and provider/filename integration.
            targets = ["//:clean", "//:clean_dynamic"] + (["//:fault"] if variant != "default" else [])
            if with_ubsan:
                targets.append("//:ubfault")
            bazel("build", strict, *flags, *targets, "//:shared_provider_probe", *crt_objects)
            # Importing complete runtimes must also remove the expensive LLVM
            # symbolizer source/LTO graph, not just C++ library compilation.
            consumer_actions = json.loads(bazel("aquery", strict, *flags,
                "mnemonic('(CppCompile|InternalizeSymbolizerBitcode|CompileInternalSymbolizerObject|IsolateSymbolizerPersonality)', deps(set(" + " ".join(targets + crt_objects) + ")))",
                "--output=jsonproto"))
            for action in consumer_actions.get("actions", []):
                assert action["mnemonic"] == "CppCompile", action
                arguments = action.get("arguments", [])
                if "-c" in arguments:
                    source_file = arguments[arguments.index("-c") + 1]
                    if source_file in ["clean.cc", "fault.cc", "ubfault.cc"]:
                        assert not any(arg.startswith("-ffile-prefix-map=") and arg.endswith("=generated")
                                       for arg in arguments), arguments
                    assert not any(part in source_file for part in
                                   ["/compiler-rt/", "/llvm/lib/", "/libcxx/src/", "/libcxxabi/src/", "/libstdc++-v3/", "/libunwind/src/"]), source_file
            crt_files = bazel("cquery", strict, *flags, "config(set(" + " ".join(crt_objects) + "), target)", "--output=files").splitlines()
            assert len(crt_files) == 2 and all("runtime_archive_" in filename and filename.endswith(".o") for filename in crt_files), crt_files
            for filename in crt_files:
                assert (output / "execroot/_main" / filename).read_bytes().startswith(b"\x7fELF"), filename
            files = bazel("cquery", strict, *flags, "config(set(" + " ".join(targets + ["//:shared_provider_probe"]) + "), target)", "--output=files")
            for target in targets:
                name = target.split(":")[1]
                binary = next(line for line in files.splitlines() if line.startswith("bazel-out/") and line.endswith("/" + name))
                result = execute([str(output / "execroot/_main" / binary)],
                                 msan_startup_attempts=msan_startup_attempts if variant == "msan" else 1,
                                 env=consumer_env)
                if name.startswith("clean"):
                    assert result.returncode == 0, (case, name, result.stderr)
                    assert result.stdout.strip() == {"libcxx": "libc++", "libstdcxx": "libstdc++"}[library], result.stdout
                    if name == "clean_dynamic":
                        # A successful process must not be rescued by the
                        # system's libstdc++. Trace the loader without running
                        # constructors, then compare the actual ELF bytes.
                        expected = output / "execroot/_main" / next(line for line in files.splitlines() if line.endswith((".so.1", ".so.6")))
                        trace = subprocess.run([str(output / "execroot/_main" / binary)], text=True, capture_output=True,
                                               env=dict(os.environ, LD_TRACE_LOADED_OBJECTS="1"))
                        loaded = re.search(r"(?m)^\s*" + re.escape(expected.name) + r"\s+=>\s+(.+?)\s+\(", trace.stdout)
                        assert trace.returncode == 0 and loaded, trace.stdout + trace.stderr
                        assert hashlib.sha256(expected.read_bytes()).digest() == hashlib.sha256(Path(loaded[1]).read_bytes()).digest(), trace.stdout
                else:
                    diagnostic = "runtime error: signed integer overflow" if name == "ubfault" else {"msan": "MemorySanitizer: use-of-uninitialized-value",
                                  "asan": "AddressSanitizer: heap-buffer-overflow",
                                  "ubsan": "runtime error: signed integer overflow"}[variant]
                    assert result.returncode != 0 and diagnostic in result.stderr, (case, name, result.returncode, result.stdout, result.stderr)
                    if name == "fault" and variant in ["asan", "msan"]:
                        assert "read_memory" in result.stderr and re.search(r"fault\.cc:\d+", result.stderr), (case, "missing internal symbolization", result.stderr)
            # Mismatched custom profiles must not silently use generic archives.
            failure = bazel("cquery", strict, *flags, "--@llvm//config:runtime_profile=//:tuned", facade, success=False)
            assert "NO COMPATIBLE PREBUILT RUNTIME" in failure, failure
            # Hold the CPU, C++ library and profile constant: an archive for
            # another glibc baseline must not satisfy this exact selector.
            failure = bazel("cquery", strict, *flags, f"--platforms=//:{library}_mismatch_glibc",
                            facade, success=False)
            assert "NO COMPATIBLE PREBUILT RUNTIME" in failure, failure
            print(f"{case}: glibc {glibc_version} archive rejected for glibc {mismatch_glibc} target", flush=True)
            report.append({"case": case, "passed": True})
            (root / "results.json").write_text(json.dumps(report, indent=2) + "\n")
            print(f"{case}: prebuilt selected; clean/fault behavior verified", flush=True)
        # An actual build tool must select execution runtimes, not the target's
        # MSan or standard-library variant. Exercise this separately from main.
        bazel("build", strict, *flags, "//:execution_probe")
        probe_files = bazel("cquery", strict, *flags, "//:execution_probe", "--output=files")
        probe = next(line for line in probe_files.splitlines() if line.startswith("bazel-out/") and line.endswith("execution_probe.txt"))
        assert (output / "execroot/_main" / probe).read_text().strip() == "libc++", probe_files
        other_cpu = "x86_64" if cpu == "aarch64" else "aarch64"
        failure = bazel("cquery", strict, *flags, f"--platforms=@llvm//platforms:linux_{other_cpu}",
                        "@llvm//runtimes/libcxx:libcxx.static", success=False)
        assert "NO COMPATIBLE PREBUILT RUNTIME" in failure, failure
        if verify_custom:
            custom_flags = [*flags, "--@llvm//config:runtime_profile=//:tuned"]
            stage(custom_flags, bundles + [bundle + "_execution" for bundle in bundles], release=False)
            selected = bazel("cquery", strict, *custom_flags, facade, "--output=files")
            assert "runtime_archive_" in selected, selected
            actions = bazel("aquery", "--@llvm//config:runtime_allow_download=false", *custom_flags,
                            f"mnemonic('CppCompile', deps({facade}))", "--output=text")
            for option in ["-O1", "-g", "-mtune=generic", "-DRUNTIME_CXX_PROFILE=1"]:
                assert option in actions, option
            bazel("build", strict, *custom_flags, "//:clean", "//:clean_dynamic", "//:execution_probe")
            files = bazel("cquery", strict, *custom_flags,
                          "config(set(//:clean //:clean_dynamic //:execution_probe), target)", "--output=files").splitlines()
            for name in ["clean", "clean_dynamic"]:
                binary = next(line for line in files if line.startswith("bazel-out/") and line.endswith("/" + name))
                result = execute([str(output / "execroot/_main" / binary)],
                                 msan_startup_attempts=msan_startup_attempts if variant == "msan" else 1,
                                 env=consumer_env)
                assert result.returncode == 0 and result.stdout.strip() == {"libcxx": "libc++", "libstdcxx": "libstdc++"}[library], (name, result.returncode, result.stdout, result.stderr)
            probe = next(line for line in files if line.startswith("bazel-out/") and line.endswith("/execution_probe.txt"))
            assert (output / "execroot/_main" / probe).read_text().strip() == "libc++", probe
            print(f"{version}/{library}: complete custom profile built, staged and selected; static/shared consumers and execution tool ran", flush=True)
        (published / "catalog.json").write_text(json.dumps({"schema_version": 1, "archives": release_entries}, indent=2) + "\n")
        (published / "SHA256.txt").write_text("".join(sorted(f"{entry['sha256']}  {entry['url'].rsplit('/', 1)[1]}\n" for entry in release_entries)))
    finally:
        server.shutdown()
        server.server_close()
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--llvm-version", action="append", required=True)
    parser.add_argument("--library", action="append", choices=["libcxx", "libstdcxx"])
    parser.add_argument("--variant", action="append", choices=["default", "asan", "msan", "ubsan"])
    parser.add_argument("--mode", action="append", choices=["fastbuild", "opt", "dbg"])
    parser.add_argument("--runtime-optimization", action="append", choices=["optimized", "debug"])
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--glibc-version", default="2.28", help="Target glibc ABI baseline; execution tools still use their own platform")
    parser.add_argument("--bazel-option", action="append", default=[], help="Additional Bazel resource/sandbox options")
    parser.add_argument("--verify-custom-profile", action="store_true")
    parser.add_argument("--with-ubsan", action="store_true", help="Also enable UBSan and verify its diagnostic separately from the primary sanitizer")
    parser.add_argument("--msan-startup-attempts", type=int, default=1,
                        help="Opt-in retries only for Docker/MSan ASLR startup failure; findings never retry")
    args = parser.parse_args()
    if platform.system() != "Linux":
        parser.error("Linux is required: this test does not claim MSan support on macOS/Windows")
    checkout = Path(__file__).resolve().parents[2]
    work = args.work_dir or Path(tempfile.mkdtemp(prefix="hermetic-runtime-linux-"))
    for version in args.llvm_version:
        run(checkout, work / version, version, args.library or ["libcxx", "libstdcxx"],
            args.variant or ["default", "asan", "msan", "ubsan"], args.mode or ["fastbuild", "opt", "dbg"],
            args.runtime_optimization or ["optimized", "debug"], args.verify_custom_profile, args.msan_startup_attempts, args.bazel_option,
            with_ubsan=args.with_ubsan, glibc_version=args.glibc_version)


if __name__ == "__main__":
    main()
