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

from produce import file_sha256, merge_catalogs, retain_binary, stage_archive, verify_elf_cpu, verify_runtime_notices
from execute import add_bazel_resource_arguments, bazel_resource_options, execute


def run(checkout, root, version, libraries, variants, modes, policies, verify_custom=False, msan_startup_attempts=1, bazel_options=(), with_ubsan=False, glibc_version="2.28", target_cpu=None, jobs=2, jvm_heap="3g"):
    startup_options, resource_options = bazel_resource_options(jobs, jvm_heap)
    if version not in json.loads((checkout / "llvm_versions.json").read_text()):
        raise ValueError(f"Not an indexed LLVM release: {version}")
    if (root / "MODULE.bazel").exists() and not (root / "MODULE.bazel").read_text().startswith('module(name = "runtime_linux_consumer")'):
        raise ValueError(f"Refusing to overwrite another workspace: {root}")
    root.mkdir(parents=True, exist_ok=True)
    execution_cpu = {"arm64": "aarch64", "aarch64": "aarch64", "x86_64": "x86_64"}[platform.machine()]
    cpu = target_cpu or execution_cpu
    cross = cpu != execution_cpu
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
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@llvm//toolchain/runtimes:cc_runtime_static_library.bzl", "cc_runtime_stage0_cxxstdlib_static_library")
load("@llvm//runtimes/prebuilt:profile.bzl", "runtime_profile")
load("@llvm//prebuilt/runtimes:execution_test.bzl", "execution_probe", "shared_provider_probe")
exports_files(["catalog.json"])
runtime_profile(name = "tuned", copts = ["-O1", "-g", "-mtune=generic"] + select({{"@platforms//cpu:aarch64": ["-mcpu=generic"], "@platforms//cpu:x86_64": ["-march=x86-64"]}}), cxxopts = ["-DRUNTIME_CXX_PROFILE=1"], conlyopts = ["-DRUNTIME_C_PROFILE=1"], linkopts = ["-Wl,--build-id=sha1"], visibility = ["//visibility:public"])
platform(name = "libcxx", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:gnu.{glibc_version}", "@llvm//constraints/cxxstdlib:libcxx"])
platform(name = "libstdcxx", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:gnu.{glibc_version}", "@llvm//constraints/cxxstdlib:libstdcxx.{gcc}"])
platform(name = "libcxx_mismatch_glibc", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:gnu.{mismatch_glibc}", "@llvm//constraints/cxxstdlib:libcxx"])
platform(name = "libstdcxx_mismatch_glibc", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:gnu.{mismatch_glibc}", "@llvm//constraints/cxxstdlib:libstdcxx.{gcc}"])
cc_binary(name = "clean", srcs = ["clean.cc"])
cc_binary(name = "clean_dynamic", srcs = ["clean.cc"], linkstatic = False)
# Keep application debug information for the symbolization regression without
# changing the selected runtime build profile or its optimization policy.
cc_binary(name = "fault", srcs = ["fault.cc"], copts = ["-g"], features = ["-strip_debug_symbols"])
cc_binary(name = "fault_dynamic", srcs = ["fault.cc"], copts = ["-g"], features = ["-strip_debug_symbols"], linkstatic = False)
cc_binary(name = "ubfault", srcs = ["ubfault.cc"], copts = ["-g"], features = ["-strip_debug_symbols"])
execution_probe(name = "execution_probe", tool = ":clean")
shared_provider_probe(name = "shared_provider_probe", library = select({{"@llvm//constraints/cxxstdlib:libstdcxx": "@llvm//runtimes/libstdcxx:libstdcxx.shared", "//conditions:default": "@llvm//runtimes/libcxx:libcxx.shared"}}))
genrule(name = "generated_source", srcs = ["runtime_path_probe.cc"], outs = ["generated/runtime_path_probe.cc"], cmd = "cp $(location runtime_path_probe.cc) $@")
cc_library(name = "generated_objects", srcs = [":generated_source"])
cc_runtime_stage0_cxxstdlib_static_library(name = "generated_runtime", deps = [":generated_objects"])
''')
    (root / "runtime_path_probe.cc").write_text('''int runtime_path_global[8];
int runtime_path_probe(int index) { return runtime_path_global[index]; }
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
    inspection_root = Path(tempfile.mkdtemp(prefix="verified-programs-", dir=root))
    output = root / "output"

    def bazel(command, *args, success=True):
        invocation = ["bazelisk", *startup_options, f"--output_base={output}", command,
                      "--lockfile_mode=off", "--remote_executor=", "--remote_cache=", "--bes_backend=",
                      "--experimental_remote_downloader=", "--symlink_prefix=/", *resource_options,
                      # Clang 23 does not remap ASan's module filename with
                      # -ffile-prefix-map. Normalize actual action input paths
                      # too, without dropping sanitizer instrumentation.
                      "--experimental_output_paths=strip",
                      f"--extra_execution_platforms=@llvm//platforms:linux_{execution_cpu}", *bazel_options, *args]
        progress = root / "current-bazel.log"
        with progress.open("w") as stream:
            result = subprocess.run(invocation, cwd=root, text=True, stdout=subprocess.PIPE, stderr=stream,
                                    env=dict(os.environ, USE_BAZEL_VERSION="9.3.2"))
        diagnostic = progress.read_text() + result.stdout
        (root / "last-bazel.log").write_text(diagnostic)
        if (result.returncode == 0) != success:
            raise AssertionError(f"{invocation!r}\n{diagnostic}")
        return result.stdout if success else diagnostic

    def execution_probe(flags, policy):
        bazel("build", policy, *flags, "--output_groups=+execution_tool", "//:execution_probe")
        files = bazel("cquery", policy, *flags, "//:execution_probe", "--output=files").splitlines()
        probe = next(path for path in files if path.startswith("bazel-out/") and path.endswith("execution_probe.txt"))
        assert (output / "execroot/_main" / probe).read_text().strip() == "libc++", files
        tools = bazel("cquery", policy, *flags, "//:execution_probe", "--output_groups=execution_tool", "--output=files").splitlines()
        binaries = [path for path in tools if path.startswith("bazel-out/") and path.endswith("/clean")]
        assert len(binaries) == 1, binaries
        identity = hashlib.sha256(json.dumps([flags, policy]).encode()).hexdigest()[:16]
        receipt = retain_binary(output / "execroot/_main" / binaries[0],
                                inspection_root / "execution-tools" / identity / "clean", root, execution_cpu)
        ran = execute([str(output / "execroot/_main" / binaries[0])],
                      env=consumer_env, msan_startup_attempts=msan_startup_attempts)
        assert ran.returncode == 0 and ran.stdout.strip() == "libc++", (ran.returncode, ran.stdout, ran.stderr)
        return dict(receipt, executed=True, exit=ran.returncode, stdout=ran.stdout, stderr=ran.stderr)

    def stage(flags, bundles, release=True):
        nonlocal entries, release_entries
        source = "--@llvm//config:runtime_allow_download=false"
        bazel("build", source, *flags, *bundles)
        # Query every recipe independently: equivalent native target/exec
        # recipes intentionally return the same files, and cquery unions them.
        files = "".join(bazel("cquery", source, *flags, bundle, "--output=files")
                        for bundle in bundles)
        added = []
        for filename in files.splitlines():
            if filename.endswith(".tar.gz.json"):
                destination = published if release else published / "custom"
                destination.mkdir(exist_ok=True)
                entry = stage_archive(output / "execroot/_main" / filename, destination)
                verify_runtime_notices(output / "execroot/_main" / filename.removesuffix(".json"), entry)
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

    strict = "--@llvm//config:runtime_allow_source_fallback=false"
    bundles = ["@llvm//prebuilt/runtimes:compiler_rt_linux", "@llvm//prebuilt/runtimes:cxxstdlib_linux"]
    crt_objects = ["@llvm//runtimes/compiler-rt:clang_rt." + name + ".object" for name in ["crtbegin", "crtend"]]
    # An empty external_symbolizer_path explicitly disables external tools in
    # LLVM's common sanitizer flags. The archive must carry the internal one.
    symbolizer_options = "symbolize=1:external_symbolizer_path=:allow_addr2line=0"
    consumer_env = dict({key: value for key, value in os.environ.items() if not key.startswith("LD_")}, PATH="",
                        ASAN_OPTIONS="detect_leaks=0:" + symbolizer_options,
                        MSAN_OPTIONS="exit_code=86:" + symbolizer_options,
                        UBSAN_OPTIONS="halt_on_error=1:" + symbolizer_options)

    def verify_programs(files, targets, case, library, variant):
        executions = []
        for target in targets:
            name = target.split(":")[1]
            binary = output / "execroot/_main" / next(
                line for line in files.splitlines() if line.startswith("bazel-out/") and line.endswith("/" + name))
            receipt = retain_binary(binary, inspection_root / case / name, root, cpu)
            receipt.update(program=name, executed=not cross)
            if cross:
                executions.append(receipt)
                continue
            result = execute([str(binary)],
                             msan_startup_attempts=msan_startup_attempts if variant == "msan" else 1,
                             env=consumer_env)
            receipt.update(exit=result.returncode, stdout=result.stdout, stderr=result.stderr)
            if name.startswith("clean"):
                assert result.returncode == 0, (case, name, result.stderr)
                assert result.stdout.strip() == {"libcxx": "libc++", "libstdcxx": "libstdc++"}[library], result.stdout
            else:
                diagnostic = "runtime error: signed integer overflow" if name == "ubfault" else {
                    "msan": "MemorySanitizer: use-of-uninitialized-value",
                    "asan": "AddressSanitizer: heap-buffer-overflow",
                    "ubsan": "runtime error: signed integer overflow",
                }[variant]
                assert result.returncode != 0 and diagnostic in result.stderr, (case, name, result.returncode, result.stdout, result.stderr)
                if name.startswith("fault") and variant in ["asan", "msan"]:
                    assert "read_memory" in result.stderr and re.search(r"fault\.cc:\d+", result.stderr), (case, name, "missing internal symbolization", result.stderr)
            if name.endswith("_dynamic"):
                # Check actual loaded bytes for clean and deliberately faulty
                # consumers; the system C++ library must never rescue either.
                soname = {"libcxx": "libc++.so.1", "libstdcxx": "libstdc++.so.6"}[library]
                expected = output / "execroot/_main" / next(line for line in files.splitlines() if line.endswith("/" + soname))
                trace = subprocess.run([str(binary)], text=True, capture_output=True,
                                       env=dict(consumer_env, LD_TRACE_LOADED_OBJECTS="1"))
                loaded = re.search(r"(?m)^\s*" + re.escape(soname) + r"\s+=>\s+(.+?)\s+\(", trace.stdout)
                assert trace.returncode == 0 and loaded, trace.stdout + trace.stderr
                assert file_sha256(expected) == file_sha256(Path(loaded[1])), trace.stdout
                cpp = retain_binary(expected, inspection_root / case / "libraries" / soname, root, cpu)
                receipt.update(loaded_cpp_sha256=cpp["binary_sha256"], loaded_cpp_file=cpp["binary_file"],
                               loaded_cpp_path=loaded[1], loader_trace=trace.stdout)
            executions.append(receipt)
        return executions

    custom_report = []
    generated_path_report = []

    def verify_generated_paths(flags, policy):
        if any(case["policy"] == policy for case in generated_path_report):
            return
        hashes = []
        for enabled in [False, True]:
            probe_flags = [*flags, "--@llvm//config:ubsan=" + str(enabled).lower()]
            source = "--@llvm//config:runtime_allow_download=false"
            bazel("build", source, *probe_flags, "//:generated_runtime")
            files = bazel("cquery", source, *probe_flags, "//:generated_runtime", "--output=files").splitlines()
            assert len(files) == 1 and files[0].endswith(".a"), files
            hashes.append(file_sha256(output / "execroot/_main" / files[0]))
            actions = json.loads(bazel("aquery", source, *probe_flags,
                "mnemonic('CppCompile', deps(//:generated_runtime))", "--output=jsonproto"))
            compiled = [action["arguments"] for action in actions.get("actions", [])
                        if any(arg.endswith("/generated/runtime_path_probe.cc") and not arg.startswith("-")
                               for arg in action.get("arguments", []))]
            assert compiled and all("-fsanitize=address" in args for args in compiled), actions
        assert hashes[0] == hashes[1], ("Generated ASan source paths changed the runtime bytes", hashes)
        generated_path_report.append({"policy": policy, "asan": True, "ubsan_false_sha256": hashes[0],
                                      "ubsan_true_sha256": hashes[1]})
        (root / "generated-path-results.json").write_text(json.dumps(generated_path_report, indent=2) + "\n")

    def verify_custom_profile(flags, facade, library, variant):
        custom_flags = [*flags, "--@llvm//config:runtime_profile=//:tuned"]
        custom_targets = ["//:clean", "//:clean_dynamic"]
        source_policy = "--@llvm//config:runtime_allow_download=false"
        for origin, policy in [("source", source_policy), ("prebuilt", strict)]:
            if origin == "prebuilt":
                stage(custom_flags, bundles + [bundle + "_execution" for bundle in bundles], release=False)
                selected = bazel("cquery", strict, *custom_flags, facade, "--output=files")
                assert "runtime_archive_" in selected, selected
            bazel("build", policy, *custom_flags, *custom_targets, "//:shared_provider_probe", "//:execution_probe")
            files = bazel("cquery", policy, *custom_flags,
                "config(set(" + " ".join(custom_targets + ["//:shared_provider_probe"]) + "), target)", "--output=files")
            verify_programs(files, custom_targets, f"{version}/{library}/custom/{origin}", library, variant)
            execution_probe(custom_flags, policy)
        actions = bazel("aquery", source_policy, *custom_flags,
                        f"mnemonic('CppCompile', deps({facade}))", "--output=text")
        for option in ["-O1", "-g", "-mtune=generic", "-DRUNTIME_CXX_PROFILE=1"]:
            assert option in actions, option
        assert {"aarch64": "-mcpu=generic", "x86_64": "-march=x86-64"}[cpu] in actions, actions
        custom_report.append({"library": library, "target_cpu": cpu, "execution_cpu": execution_cpu,
                              "source_programs_executed": not cross, "prebuilt_programs_executed": not cross,
                              "source_execution_tool_ran": True, "prebuilt_execution_tool_ran": True})
        (root / "custom-profile-results.json").write_text(json.dumps(custom_report, indent=2) + "\n")
        print(f"{version}/{library}: custom-profile source/prebuilt static/shared consumers {'cross-linked' if cross else 'ran'}; native execution tools ran", flush=True)

    report = []
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=published))
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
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
            if variant == "asan":
                verify_generated_paths(flags, policy)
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
            targets = ["//:clean", "//:clean_dynamic"] + (["//:fault", "//:fault_dynamic"] if variant != "default" else [])
            if with_ubsan:
                targets.append("//:ubfault")
            source_policy = "--@llvm//config:runtime_allow_download=false"
            bazel("build", source_policy, *flags, *targets, "//:shared_provider_probe", "//:execution_probe")
            source_files = bazel("cquery", source_policy, *flags,
                "config(set(" + " ".join(targets + ["//:shared_provider_probe"]) + "), target)", "--output=files")
            source_programs = verify_programs(source_files, targets, case + "/source", library, variant)
            source_tool = execution_probe(flags, source_policy)
            if cross:
                print(f"{case}: source cross-programs link for {cpu}; {execution_cpu} source build tool runs", flush=True)
            else:
                print(f"{case}: source static/shared consumer behavior verified; native build tool runs", flush=True)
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
            build_targets = [*targets, "//:shared_provider_probe", *crt_objects, "//:execution_probe"]
            bazel("build", strict, *flags, *build_targets)
            # Importing complete runtimes must also remove the expensive LLVM
            # symbolizer source/LTO graph, not just C++ library compilation.
            consumer_actions = json.loads(bazel("aquery", strict, *flags,
                "mnemonic('(CppCompile|InternalizeSymbolizerBitcode|CompileInternalSymbolizerObject|IsolateSymbolizerPersonality)', deps(set(" + " ".join(build_targets) + ")))",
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
                verify_elf_cpu(output / "execroot/_main" / filename, cpu)
            files = bazel("cquery", strict, *flags, "config(set(" + " ".join(targets + ["//:shared_provider_probe"]) + "), target)", "--output=files")
            prebuilt_programs = verify_programs(files, targets, case + "/prebuilt", library, variant)
            # Mismatched custom profiles must not silently use generic archives.
            failure = bazel("cquery", strict, *flags, "--@llvm//config:runtime_profile=//:tuned", facade, success=False)
            assert "NO COMPATIBLE PREBUILT RUNTIME" in failure, failure
            # Hold the CPU, C++ library and profile constant: an archive for
            # another glibc baseline must not satisfy this exact selector.
            failure = bazel("cquery", strict, *flags, f"--platforms=//:{library}_mismatch_glibc",
                            facade, success=False)
            assert "NO COMPATIBLE PREBUILT RUNTIME" in failure, failure
            print(f"{case}: glibc {glibc_version} archive rejected for glibc {mismatch_glibc} target", flush=True)
            prebuilt_tool = execution_probe(flags, strict)
            report.append({"case": case, "passed": True, "target_cpu": cpu,
                           "gcc_version": gcc if library == "libstdcxx" else None,
                           "execution_cpu": execution_cpu, "target_programs_executed": not cross,
                           "source_programs_executed": not cross, "prebuilt_programs_executed": not cross,
                           "source_execution_tool_ran": True, "prebuilt_execution_tool_ran": True,
                           "source_programs": source_programs, "prebuilt_programs": prebuilt_programs,
                           "source_execution_tool": source_tool, "prebuilt_execution_tool": prebuilt_tool,
                           "catalog_archive_checksums": {entry["id"]: entry["sha256"] for entry in entries}})
            (root / "results.json").write_text(json.dumps(report, indent=2) + "\n")
            if cross:
                print(f"{case}: prebuilt cross-programs link for {cpu}; {execution_cpu} build tool runs; target behavior remains unexecuted", flush=True)
            else:
                print(f"{case}: prebuilt selected; clean/fault behavior verified", flush=True)
            # Exercise the final requested configuration for *each* library,
            # not just the last library left over after the product loop.
            if verify_custom and (variant, mode, policy) == (variants[-1], modes[-1], policies[-1]):
                verify_custom_profile(flags, facade, library, variant)
        # An actual build tool must select execution runtimes, not the target's
        # MSan or standard-library variant. Exercise this separately from main.
        execution_probe(flags, strict)
        if not cross:
            # A native-only catalog has no other CPU. A cross catalog includes
            # both CPUs intentionally, so this absence test does not apply.
            other_cpu = "x86_64" if cpu == "aarch64" else "aarch64"
            failure = bazel("cquery", strict, *flags, f"--platforms=@llvm//platforms:linux_{other_cpu}",
                            "@llvm//runtimes/libcxx:libcxx.static", success=False)
            assert "NO COMPATIBLE PREBUILT RUNTIME" in failure, failure
        (published / "catalog.json").write_text(json.dumps({"schema_version": 1, "archives": release_entries}, indent=2) + "\n")
        (published / "SHA256.txt").write_text("".join(sorted(f"{entry['sha256']}  {entry['url'].rsplit('/', 1)[1]}\n" for entry in release_entries)))
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    add_bazel_resource_arguments(parser)
    parser.add_argument("--llvm-version", action="append", required=True)
    parser.add_argument("--library", action="append", choices=["libcxx", "libstdcxx"])
    parser.add_argument("--variant", action="append", choices=["default", "asan", "msan", "ubsan"])
    parser.add_argument("--mode", action="append", choices=["fastbuild", "opt", "dbg"])
    parser.add_argument("--runtime-optimization", action="append", choices=["optimized", "debug"])
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--target-cpu", choices=["aarch64", "x86_64"],
                        help="Cross-build for this CPU while executing build tools on the actual native CPU; target programs are not run")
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
            with_ubsan=args.with_ubsan, glibc_version=args.glibc_version, target_cpu=args.target_cpu,
            jobs=args.jobs, jvm_heap=args.jvm_heap)


if __name__ == "__main__":
    main()
