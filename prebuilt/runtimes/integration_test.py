#!/usr/bin/env python3
"""Real producer/HTTP-consumer test; deliberately runs outside Bazel's sandbox.

Run: python3 prebuilt/runtimes/integration_test.py --llvm-version 23.1.2
     --llvm-version 23.1.6
"""

import argparse
import functools
import http.server
import json
import os
import platform
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading


def verify_sanitizer_guard(bazel, root, output, strict):
    """Check diagnostics and execute every workaround with both runtime origins."""
    combined = ["--@llvm//config:asan=true", "--@llvm//config:ubsan=true"]
    reports = []
    for origin, policy in [("prebuilt", strict), ("source", "--@llvm//config:runtime_allow_download=false")]:
        if platform.machine() == "arm64":
            failure = bazel("build", policy, *combined, "//:clean", success=False)
            for expected in ["UNSUPPORTED DARWIN SANITIZER CONFIGURATION", "LLVM #224309",
                             "darwin_linker=apple", "--features=no_exceptions",
                             "--cxxopt=-fno-sanitize=function"]:
                assert expected in failure, failure
            print(f"{origin}: unsafe Darwin sanitizer configuration fails clearly before linking", flush=True)
        for workaround, options in [
            ("no_exceptions", ["--features=no_exceptions"]),
            ("target_no_exceptions", []),
            ("no_function_check", ["--cxxopt=-fno-sanitize=function"]),
            ("apple_linker", ["--@llvm//config:darwin_linker=apple"]),
        ]:
            names = ["clean", "fault", "ubfault"]
            if workaround == "target_no_exceptions":
                names = ["no_exceptions"]
            elif workaround != "no_exceptions":
                names.append("exceptions")
            targets = ["//:" + name for name in names]
            flags = [policy, *combined, *options]
            bazel("build", *flags, *targets)
            files = bazel("cquery", *flags, "set(" + " ".join(targets) + ")", "--output=files")
            executions = []
            for name in names:
                binary = next(line for line in files.splitlines()
                              if line.startswith("bazel-out/") and line.endswith("/" + name))
                result = subprocess.run([str(output / "execroot/_main" / binary)],
                    capture_output=True, text=True,
                    env=dict(os.environ, ASAN_OPTIONS="detect_leaks=0", UBSAN_OPTIONS="halt_on_error=1"))
                if name in ["clean", "no_exceptions", "exceptions"]:
                    expected = "exception caught" if name == "exceptions" else "runtime consumer"
                    assert result.returncode == 0 and result.stdout.strip() == expected, result
                else:
                    diagnostic = ("AddressSanitizer: heap-buffer-overflow" if name == "fault"
                                  else "runtime error: signed integer overflow")
                    assert result.returncode != 0 and diagnostic in result.stderr, result
                executions.append({"program": name, "returncode": result.returncode,
                                   "stdout": result.stdout, "stderr": result.stderr})
            reports.append({"origin": origin, "workaround": workaround, "passed": True,
                            "executions": executions})
            root.joinpath("sanitizer-guard-results.json").write_text(json.dumps(reports, indent=2) + "\n")
            print(f"{origin}/{workaround}: " + ", ".join(names) + " pass", flush=True)


def run(version, checkout, work, cross_target=False):
    if version not in json.loads((checkout / "llvm_versions.json").read_text()):
        raise ValueError(f"Not an indexed LLVM release: {version!r}")
    root = work / version
    if root.joinpath("MODULE.bazel").exists() and not root.joinpath("MODULE.bazel").read_text().startswith('module(name = "runtime_consumer")'):
        raise ValueError(f"Refusing to overwrite a non-test workspace: {root}")
    root.mkdir(parents=True, exist_ok=True)
    output = root / "output"
    execution_cpu = {"arm64": "aarch64", "x86_64": "x86_64"}[platform.machine()]
    target_cpu = ("x86_64" if execution_cpu == "aarch64" else "aarch64") if cross_target else execution_cpu
    platform_options = [
        f"--platforms=@llvm//platforms:macos_{target_cpu}",
        f"--extra_execution_platforms=@llvm//platforms:macos_{execution_cpu}",
    ] if cross_target else []
    root.joinpath("MODULE.bazel").write_text(f'''module(name = "runtime_consumer")
bazel_dep(name = "llvm", version = "0.0.0")
bazel_dep(name = "rules_cc", version = "0.2.28")
bazel_dep(name = "bazel_skylib", version = "1.9.0")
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
    root.joinpath("BUILD.bazel").write_text('''load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@llvm//runtimes/prebuilt:profile.bzl", "runtime_profile")
load("@llvm//prebuilt/runtimes:execution_test.bzl", "execution_probe")
load("@bazel_skylib//rules:common_settings.bzl", "bool_flag")
load("@rules_cc//cc/toolchains:args.bzl", "cc_args")
load("@rules_cc//cc/toolchains:args_list.bzl", "cc_args_list")
exports_files(["catalog.json"])
bool_flag(name = "custom_runtime_enabled", build_setting_default = True, visibility = ["//visibility:public"])
runtime_profile(name = "tuned", copts = ["-O1", "-g", "-mtune=generic"])
cc_args(name = "opaque_options", actions = ["@rules_cc//cc/toolchains/actions:compile_actions"], args = ["-DOPAQUE_RUNTIME_PROFILE"])
cc_args_list(name = "opaque_profile", args = [":opaque_options"])
cc_binary(name = "clean", srcs = ["clean.cc"], linkstatic = False)
cc_binary(name = "fault", srcs = ["fault.cc"], linkstatic = False)
cc_binary(name = "ubfault", srcs = ["ubfault.cc"], linkstatic = False)
cc_binary(name = "exceptions", srcs = ["exceptions.cc"], linkstatic = False)
cc_binary(name = "no_exceptions", srcs = ["clean.cc"], features = ["no_exceptions"], linkstatic = False)
execution_probe(name = "execution_probe", tool = ":clean")
''')
    root.joinpath("clean.cc").write_text('#include <cstdio>\nint main() { std::puts("runtime consumer"); return 0; }\n')
    root.joinpath("fault.cc").write_text('''#include <stdlib.h>
int main(int argc, char**) {
  char* memory = static_cast<char*>(malloc(1));
  // Preserve the heap load itself when the consumer is optimized.
  volatile char value = static_cast<volatile char*>(memory)[argc];
  free(memory);
  return value;
}
''')
    root.joinpath("ubfault.cc").write_text('''int main() {
  volatile int maximum = 2147483647;
  return maximum + 1;
}
''')
    root.joinpath("exceptions.cc").write_text('''#include <cstdio>
#include <stdexcept>
int main() {
  try { throw std::runtime_error("runtime"); }
  catch (const std::exception&) { std::puts("exception caught"); return 0; }
  return 1;
}
''')
    index_path = root / "catalog.json"

    def index(entries):
        index_path.write_text(json.dumps({"schema_version": 1, "archives": entries}))

    def bazel(command, *args, success=True):
        invocation = ["bazelisk", "--batch", f"--output_base={output}", command,
                      "--remote_cache=", "--bes_backend=", "--experimental_remote_downloader=",
                      "--jobs=8", "--lockfile_mode=off", "--symlink_prefix=/", *platform_options, *args]
        result = subprocess.run(invocation, cwd=root, text=True, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT,
                                env=dict(os.environ, USE_BAZEL_VERSION="9.3.2"))
        root.joinpath("last-bazel.log").write_text(result.stdout)
        if (result.returncode == 0) != success:
            raise AssertionError(f"{invocation!r}\n{result.stdout}")
        return result.stdout

    index([])
    bundle = "@llvm//prebuilt/runtimes:compiler_rt_darwin"
    execution_bundle = bundle + "_execution"
    target = "@llvm//runtimes/compiler-rt:clang_rt.asan.shared"
    strict = "--@llvm//config:runtime_allow_source_fallback=false"
    print(f"{version}: building source archive", flush=True)
    bazel("build", "--@llvm//config:runtime_allow_download=false", bundle, execution_bundle)
    files = bazel("cquery", "--@llvm//config:runtime_allow_download=false", "set(" + bundle + " " + execution_bundle + ")", "--output=files")
    paths = [Path(line) for line in files.splitlines() if line.endswith(".tar.gz.json")]
    if len(paths) != 2:
        raise AssertionError(files)
    published = root / "published"
    published.mkdir(exist_ok=True)
    entries = []
    archives = []
    for path in paths:
        manifest_path = output / "execroot/_main" / path
        entries.append(json.loads(manifest_path.read_text()))
        archive_path = Path(str(manifest_path).removesuffix(".json"))
        archives.append(archive_path)
        destination = published / archive_path.name
        if destination.exists():
            destination.chmod(0o644)
        shutil.copyfile(archive_path, destination)
    requests = []

    class Handler(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *_args):
            pass

        def do_GET(self):
            requests.append(self.path)
            super().do_GET()

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=published))
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    for entry, archive in zip(entries, archives):
        entry["url"] = f"http://127.0.0.1:{server.server_port}/{archive.name}"
        entry["flag_values"] = {"//:custom_runtime_enabled": "true"}
    # Zero SHA has no valid cached preimage: disabling downloads must avoid
    # even trying it, rather than merely succeeding via a warm repository cache.
    index([dict(entry, id=entry["id"] + "-disabled-probe", sha256="0" * 64) for entry in entries])
    try:
        # This must be first, before the archive is cached.
        bazel("build", "--@llvm//config:runtime_allow_download=false", strict, target)
        assert not requests, f"disabled downloads still fetched: {requests}"
        print(f"{version}: disabled downloads do not contact the archive server", flush=True)
        index(entries)
        bazel("build", strict, target)
        selected = bazel("cquery", strict, target, "--output=files")
        assert "runtime_archive_" in selected, selected
        application_flags = bazel("cquery", strict, "--copt=-O0", "--copt=-g", target, "--output=files")
        assert "runtime_archive_" in application_flags, application_flags
        actions = bazel("aquery", strict, "mnemonic('CppCompile', deps(" + target + "))", "--output=text")
        assert "Mnemonic: CppCompile" not in actions, actions
        print(f"{version}: HTTP prebuilt selected; no runtime compilation actions", flush=True)

        if cross_target:
            # Target and execution archives must both be present, but the
            # application must never execute as a test on the other CPU.
            assert {constraint for entry in entries for constraint in entry["constraint_values"]
                    if constraint.startswith("@platforms//cpu:")} == {
                        "@platforms//cpu:" + target_cpu, "@platforms//cpu:" + execution_cpu,
                    }, entries
            flags = [strict, "--@llvm//config:asan=true"]
            bazel("build", *flags, "//:clean", "//:fault", "//:execution_probe", target)
            # The same label also exists in cfg=exec through execution_probe.
            # Select the top-level configuration instead of the first filename.
            files = bazel("cquery", *flags, "config(set(//:clean //:fault //:execution_probe " + target + "), target)", "--output=files").splitlines()
            for name in ["clean", "fault"]:
                binary = next(line for line in files if line.startswith("bazel-out/") and line.endswith("/" + name))
                architecture = subprocess.check_output(["/usr/bin/lipo", "-archs", str(output / "execroot/_main" / binary)], text=True).strip()
                assert architecture == {"aarch64": "arm64", "x86_64": "x86_64"}[target_cpu], (binary, architecture)
            library = next(line for line in files if "runtime_archive_" in line and line.endswith("/libclang_rt.asan_osx_dynamic.dylib"))
            architecture = subprocess.check_output(["/usr/bin/lipo", "-archs", str(output / "execroot/_main" / library)], text=True).strip()
            assert architecture == {"aarch64": "arm64", "x86_64": "x86_64"}[target_cpu], architecture
            probe = next(line for line in files if line.startswith("bazel-out/") and line.endswith("/execution_probe.txt"))
            assert (output / "execroot/_main" / probe).read_text().strip() == "runtime consumer", probe
            tool_files = bazel("cquery", *flags, "deps(//:execution_probe)", "--output=files").splitlines()
            tool = next(line for line in tool_files if line.startswith("bazel-out/") and "-exec/" in line and line.endswith("/clean"))
            architecture = subprocess.check_output(["/usr/bin/lipo", "-archs", str(output / "execroot/_main" / tool)], text=True).strip()
            assert architecture == {"aarch64": "arm64", "x86_64": "x86_64"}[execution_cpu], architecture
            report = {"llvm_version": version, "execution_cpu": execution_cpu, "target_cpu": target_cpu,
                      "target_binaries_built": True, "target_runtime_verified": True, "execution_tool_ran": True}
            root.joinpath("cross-results.json").write_text(json.dumps(report, indent=2) + "\n")
            print(f"{version}: {target_cpu} application/runtime built from selected prebuilts; {execution_cpu} execution tool ran", flush=True)
            return entries

        # Selector/provider-only fixture: reuse valid archive members under
        # library facade keys, without pretending these are real C++ stdlibs.
        # Derived linker names must use the selected base file, not require a
        # second catalog key or silently rebuild the original source library.
        generic = next(entry for entry in entries if entry["build_profile"]["compilation_mode"] == "fastbuild")
        fixture = dict(generic, id=generic["id"] + "-link-name-fixture", component="link-name-test-fixture",
                       constraint_values=generic["constraint_values"] + ["@llvm//constraints/cxxstdlib:libcxx"],
                       artifacts={
                           "libcxx/libcxx.static": generic["artifacts"]["compiler-rt/clang_rt.asan_static.static"],
                           "libcxx/libcxxabi.static": generic["artifacts"]["compiler-rt/clang_rt.asan_static.static"],
                           "libunwind/libunwind.static": generic["artifacts"]["compiler-rt/clang_rt.asan_static.static"],
                       })
        index(entries + [fixture])
        derived = ["@llvm//runtimes/libcxx:libcxx.static.gnu_link_name",
                   "@llvm//runtimes/libcxx:libcxxabi.static.gnu_link_name",
                   "@llvm//runtimes/libunwind:libunwind.static.gnu_link_name",
                   "@llvm//runtimes/libcxx:libcxx_msvc_library_search_directory"]
        bazel("build", strict, *derived)
        files = bazel("cquery", strict, "set(" + " ".join(derived) + ")", "--output=files")
        for name in ["libc++.a", "libc++abi.a", "libunwind.a"]:
            assert name in files, files
        selected_base = bazel("cquery", strict, "@llvm//runtimes/libcxx:libcxx.static", "--output=files")
        assert "runtime_archive_" in selected_base, selected_base
        directory = next(line for line in files.splitlines() if line.startswith("bazel-out/") and line.endswith("/libcxx_msvc_library_search_directory"))
        assert (output / "execroot/_main" / directory / "libc++.lib").is_file(), files
        index(entries)

        for option in ["--@llvm//config:runtimes_optimization_mode=debug",
                       "--@llvm//config:runtime_profile=//:tuned",
                       "--@llvm//config:runtime_profile=//:opaque_profile",
                       "--features=thin_lto", "--@llvm//config:msan=true",
                       "--fission=yes", "--force_pic", "--collect_code_coverage", "--strip=never",
                       "--//:custom_runtime_enabled=false",
                       "--platforms=@llvm//platforms:macos_" + ("x86_64" if platform.machine() == "arm64" else "aarch64")]:
            failure = bazel("cquery", strict, option, target, success=False)
            assert "NO COMPATIBLE PREBUILT RUNTIME" in failure, failure
        fallback = bazel("cquery", "--@llvm//config:runtimes_optimization_mode=debug", target, "--output=files")
        assert "runtime_archive_" not in fallback and "llvm-project" in fallback, fallback
        print(f"{version}: profile, features and target mismatches reject/fall back correctly", flush=True)

        # Source fallback must really apply the custom flags (not merely record them).
        argv = bazel("aquery", "--@llvm//config:runtime_profile=//:tuned", "deps(" + target + ")", "--output=text")
        for option in ["-O1", "-g", "-mtune=generic"]:
            assert option in argv, (option, argv)
        bazel("build", "--@llvm//config:runtime_profile=//:tuned", target)

        # Exercise the CcInfo, resource directory and real runtime loader path.
        bazel("build", strict, "--@llvm//config:asan=true", "//:clean", "//:fault", "//:exceptions")
        for executable, expected in [("clean", 0), ("fault", None), ("exceptions", 0)]:
            files = bazel("cquery", strict, "--@llvm//config:asan=true", "//:" + executable, "--output=files")
            binary = next(line for line in files.splitlines() if line.startswith("bazel-out/") and line.endswith("/" + executable))
            result = subprocess.run([str(output / "execroot/_main" / binary)],
                                    capture_output=True, text=True,
                                    env=dict(os.environ, ASAN_OPTIONS="detect_leaks=0"))
            if expected == 0:
                assert result.returncode == 0, result.stderr
            else:
                assert result.returncode != 0 and "AddressSanitizer: heap-buffer-overflow" in result.stderr, result.stderr
        print(f"{version}: clean ASan binary runs; intentional heap overflow detected", flush=True)
        for sanitizer_flags in [["--@llvm//config:ubsan=true"]]:
            bazel("build", strict, *sanitizer_flags, "//:clean", "//:ubfault", "//:exceptions")
            files = bazel("cquery", strict, *sanitizer_flags, "set(//:clean //:ubfault //:exceptions)", "--output=files")
            for name in ["clean", "ubfault", "exceptions"]:
                binary = next(line for line in files.splitlines() if line.startswith("bazel-out/") and line.endswith("/" + name))
                result = subprocess.run([str(output / "execroot/_main" / binary)], capture_output=True, text=True,
                                        env=dict(os.environ, UBSAN_OPTIONS="halt_on_error=1", ASAN_OPTIONS="detect_leaks=0"))
                if name != "ubfault":
                    assert result.returncode == 0, result.stderr
                else:
                    assert result.returncode != 0 and "runtime error: signed integer overflow" in result.stderr, result.stderr
        print(f"{version}: UBSan binary detects signed overflow", flush=True)
        verify_sanitizer_guard(bazel, root, output, strict)
        failure = bazel("cquery", bundle, success=False)
        assert "Runtime publication requires" in failure, failure

        # A selected corrupt archive must fail closed even with source fallback on.
        corrupt = [dict(entry, id=entry["id"] + "-bad", sha256="0" * 64) for entry in entries]
        index(corrupt)
        failure = bazel("build", target, success=False)
        assert "checksum" in failure.lower(), failure
        index(entries)
        print(f"{version}: selected checksum failures are not hidden by source fallback", flush=True)

        command = [sys.executable, str(checkout / "prebuilt/runtimes/produce.py"),
                   "--workspace", str(root), "--output-dir", str(root / "staged"),
                   "--bazel-startup-option=--batch", f"--bazel-startup-option=--output_base={output}",
                   "--bundle", bundle, "--bundle", execution_bundle,
                   "--bazel-option=--remote_cache=", "--bazel-option=--bes_backend=",
                   "--bazel-option=--experimental_remote_downloader=", "--bazel-option=--jobs=8"]
        result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                env=dict(os.environ, USE_BAZEL_VERSION="9.3.2"))
        root.joinpath("publication.log").write_text(result.stdout)
        assert result.returncode == 0, result.stdout
        staged = json.loads((root / "staged/catalog.json").read_text())
        expected_ids = {entry["id"] for entry in entries}
        assert expected_ids <= {entry["id"] for entry in staged["archives"]}, staged
        print(f"{version}: publication CLI stages both profiles and their checksummed catalog", flush=True)
    finally:
        server.shutdown()
        server.server_close()
    return entries


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--llvm-version", action="append", required=True)
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--cross-target", action="store_true", help="Build for the other macOS CPU and run only the native execution tool")
    args = parser.parse_args()
    checkout = Path(__file__).resolve().parents[2]
    work = args.work_dir or Path(tempfile.mkdtemp(prefix="hermetic-runtime-integration-"))
    print(f"Integration evidence: {work}", flush=True)
    for version in args.llvm_version:
        run(version, checkout, work, cross_target=args.cross_target)


if __name__ == "__main__":
    main()
