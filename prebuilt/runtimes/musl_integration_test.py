#!/usr/bin/env python3
"""Normal Bazel dynamic-musl source/downloaded consumers, without manual relinks.

Run on Linux, outside a Bazel sandbox. The test deploys its selected loader to
an explicit temporary deployment directory; it never modifies /lib or disables
ASLR. External symbolizers are disabled. No release assets are uploaded.
"""

import argparse
import functools
import hashlib
import http.server
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import tempfile
import threading
from urllib.parse import urlsplit

from execute import execute
from produce import merge_catalogs, stage_archive


def run(checkout, root, version, libraries, variants, bazel_options=(), msan_startup_attempts=1, output_dir=None):
    if version not in json.loads((checkout / "llvm_versions.json").read_text()):
        raise ValueError(f"Not an indexed LLVM version: {version}")
    module = root / "MODULE.bazel"
    if module.exists() and not module.read_text().startswith('module(name = "runtime_linux_consumer")'):
        raise ValueError(f"Refusing to overwrite another workspace: {root}")
    root.mkdir(parents=True, exist_ok=True)
    cpu = {"arm64": "aarch64", "aarch64": "aarch64", "x86_64": "x86_64"}[platform.machine()]
    gcc = re.search(r'DEFAULT_GCC_VERSION = "([^"]+)"', (checkout / "3rd_party/gcc/version.bzl").read_text())[1]
    module.write_text(f'''module(name = "runtime_linux_consumer")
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
    (root / "BUILD.bazel").write_text(f'''load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@llvm//prebuilt/runtimes:execution_test.bzl", "execution_probe")
load("@llvm//toolchain/runtimes:cc_runtime_binary.bzl", "cc_runtime_stage1_hosted_binary")
exports_files(["catalog.json"])
platform(name = "libcxx", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:musl", "@llvm//constraints/cxxstdlib:libcxx"])
platform(name = "libstdcxx", constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:musl", "@llvm//constraints/cxxstdlib:libstdcxx.{gcc}"])
cc_binary(name = "clean", srcs = ["clean.cc"])
cc_binary(name = "clean_dynamic", srcs = ["clean.cc"], linkstatic = False)
cc_binary(name = "fault", srcs = ["fault.cc"], copts = ["-g"], features = ["-strip_debug_symbols"])
cc_binary(name = "fault_dynamic", srcs = ["fault.cc"], linkstatic = False, copts = ["-g"], features = ["-strip_debug_symbols"])
execution_probe(name = "execution_probe", tool = ":clean")
cc_runtime_stage1_hosted_binary(name = "bootstrap", srcs = ["bootstrap.c"])
''')
    (root / "bootstrap.c").write_text('#include <stdio.h>\nint main(void) { puts("bootstrap"); return 0; }\n')
    (root / "clean.cc").write_text('''#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <sstream>
#include <stdexcept>
#include <string>
#include <thread>
#include <vector>
thread_local int tls_value = 7;
int main() {
  if (tls_value != 7) return 1;
  tls_value = 19;
  int worker_result = 0;
  std::thread worker([&] {
    if (tls_value != 7) { worker_result = 2; return; }
    tls_value = 23;
    std::vector<std::string> values = {"musl", "runtime"};
    std::istringstream input("42");
    int initialized_by_library;
    input >> initialized_by_library;
    if (initialized_by_library != 42 || values.at(1) != "runtime") worker_result = 3;
    char* memory = static_cast<char*>(std::malloc(16));
    std::memcpy(memory, "initialized", 12);
    if (std::strcmp(memory, "initialized")) worker_result = 4;
    std::free(memory);
    try { throw std::runtime_error(values.at(0)); }
    catch (const std::exception& error) { if (std::string(error.what()) != "musl") worker_result = 5; }
  });
  worker.join();
  if (worker_result || tls_value != 19) return worker_result ? worker_result : 6;
#ifdef _LIBCPP_VERSION
  std::puts("libc++");
#else
  std::puts("libstdc++");
#endif
}
''')
    (root / "fault.cc").write_text('''#include <cstdlib>
#include <thread>
__attribute__((noinline)) int read_memory(const volatile int* memory) {
  return *memory;
}
int main() {
  std::thread worker([] {
    int* memory = static_cast<int*>(std::malloc(sizeof(int)));
    volatile int value = read_memory(memory);
    std::free(memory);
    (void)value;
  });
  worker.join();
}
''')
    index = root / "catalog.json"
    index.write_text(json.dumps({"schema_version": 1, "archives": []}))
    # A new local verification directory avoids pretending prototype iterations
    # are released runtime recipe revisions, while preserving older evidence.
    published = output_dir or Path(tempfile.mkdtemp(prefix="musl-published-", dir=root))
    published.mkdir(parents=True, exist_ok=True)
    deployment_root = Path(tempfile.mkdtemp(prefix="musl-deploy-", dir=root))
    output = root / "output"
    execution_root = output / "execroot/_main"

    def bazel(command, *args, success=True):
        invocation = ["bazelisk", f"--output_base={output}", "--host_jvm_args=-Xmx3g", command,
                      "--lockfile_mode=off", "--remote_cache=", "--bes_backend=", "--experimental_remote_downloader=",
                      "--symlink_prefix=/", "--jobs=4", f"--extra_execution_platforms=@llvm//platforms:linux_{cpu}",
                      *bazel_options, *args]
        with (root / "musl-current-bazel.log").open("w") as stream:
            result = subprocess.run(invocation, cwd=root, text=True, stdout=subprocess.PIPE, stderr=stream,
                                    env=dict(os.environ, USE_BAZEL_VERSION="9.3.2"))
        diagnostic = (root / "musl-current-bazel.log").read_text() + result.stdout
        if (result.returncode == 0) != success:
            raise AssertionError(f"{invocation!r}\n{diagnostic}")
        return result.stdout if success else diagnostic

    def files(flags, *targets):
        return bazel("cquery", *flags, "config(set(" + " ".join(targets) + "), target)", "--output=files").splitlines()

    class Handler(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *_args):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=published))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    source = "--@llvm//config:runtime_allow_download=false"
    strict = "--@llvm//config:runtime_allow_source_fallback=false"
    entries = []
    previous = published / "catalog.json"
    release_entries = merge_catalogs(json.loads(previous.read_text()))["archives"] if previous.exists() else []
    results = []

    def stage(flags, bundles):
        nonlocal entries, release_entries
        bazel("build", source, *flags, *bundles)
        manifests = [filename for filename in files([source, *flags], *bundles) if filename.endswith(".tar.gz.json")]
        assert len(manifests) == len(bundles), manifests
        for filename in manifests:
            entry = stage_archive(execution_root / filename, published)
            release_entries = merge_catalogs({"schema_version": 1, "archives": release_entries},
                                            {"schema_version": 1, "archives": [entry]})["archives"]
            local = dict(entry, url=f"http://127.0.0.1:{server.server_port}/" + entry["url"].rsplit("/", 1)[1])
            entries = merge_catalogs({"schema_version": 1, "archives": entries},
                                    {"schema_version": 1, "archives": [local]})["archives"]
        index.write_text(json.dumps({"schema_version": 1, "archives": entries}))

    try:
        for library in libraries:
            for variant in variants:
                print(f"{version}/{library}/{variant}: normal dynamic-musl Bazel consumers", flush=True)
                flags = [f"--platforms=//:{library}", "-c", "opt", "--@llvm//config:musl_linkage=dynamic",
                         f"--@llvm//config:msan={'true' if variant == 'msan' else 'false'}"]
                targets = ["//:clean", "//:clean_dynamic"] + (["//:fault", "//:fault_dynamic"] if variant == "msan" else [])
                for origin in ["source", "downloaded"]:
                    deployment = deployment_root / library / variant / origin
                    deployment.mkdir(parents=True, exist_ok=True)
                    loader = deployment / f"ld-musl-{cpu}.so.1"
                    consumer_flags = [*flags, f"--@llvm//config:musl_dynamic_linker={loader}", source if origin == "source" else strict]
                    bazel("build", *consumer_flags, *targets, "@llvm//runtimes/musl:musl_libc.so")
                    selected = files(consumer_flags, "@llvm//runtimes/musl:musl_libc.shared")
                    assert len(selected) == 1, selected
                    if origin == "downloaded":
                        assert "runtime_archive_" in selected[0], selected
                    assert (execution_root / selected[0]).stat().st_mode & 0o111, selected
                    shutil.copy2(execution_root / selected[0], loader)
                    shared_runtime = f"@llvm//runtimes/{library}:{library}.shared"
                    selected_files = files(consumer_flags, *targets, shared_runtime)
                    for target in targets:
                        name = target.split(":")[1]
                        binary = execution_root / next(line for line in selected_files if line.startswith("bazel-out/") and line.endswith("/" + name))
                        headers = subprocess.check_output(["readelf", "--program-headers", "--wide", binary], text=True)
                        assert f"Requesting program interpreter: {loader}]" in headers, headers
                        assert "GLIBC_" not in subprocess.check_output(["readelf", "--version-info", binary], text=True)
                        trace = subprocess.run([loader, "--list", binary], text=True, capture_output=True, check=True)
                        assert "ld-linux" not in trace.stdout and "libc.so.6" not in trace.stdout, trace.stdout
                        if name.endswith("dynamic"):
                            soname = {"libcxx": "libc++.so.1", "libstdcxx": "libstdc++.so.6"}[library]
                            loaded = re.search(re.escape(soname) + r"\s+=>\s+(.+?)\s+\(", trace.stdout)
                            assert loaded, trace.stdout
                            expected = execution_root / next(line for line in selected_files if line.endswith("/" + soname))
                            assert hashlib.sha256(expected.read_bytes()).digest() == hashlib.sha256(Path(loaded[1]).read_bytes()).digest(), trace.stdout
                        env = dict(os.environ, PATH="", MSAN_OPTIONS="exit_code=86:symbolize=1:external_symbolizer_path=:allow_addr2line=0")
                        ran = execute([str(binary)], env=env, msan_startup_attempts=msan_startup_attempts if variant == "msan" else 1)
                        if name.startswith("clean"):
                            assert ran.returncode == 0 and ran.stdout.strip() == {"libcxx": "libc++", "libstdcxx": "libstdc++"}[library], (name, ran.returncode, ran.stdout, ran.stderr)
                        else:
                            assert ran.returncode == 86 and "MemorySanitizer: use-of-uninitialized-value" in ran.stderr, (name, ran.returncode, ran.stderr)
                            assert "read_memory" in ran.stderr and re.search(r"fault\.cc:\d+", ran.stderr), ran.stderr
                        results.append({"library": library, "variant": variant, "origin": origin, "program": name,
                                        "exit": ran.returncode, "stdout": ran.stdout, "stderr": ran.stderr,
                                        "loader_sha256": hashlib.sha256(loader.read_bytes()).hexdigest()})
                        (root / "musl-results.json").write_text(json.dumps(results, indent=2) + "\n")
                        print(f"{library}/{variant}/{origin}/{name}: exit {ran.returncode}, linkage and diagnostics verified", flush=True)
                    if origin == "source":
                        bundles = ["@llvm//prebuilt/runtimes:" + name for name in ["compiler_rt_linux", "cxxstdlib_linux", "musl_linux"]]
                        bundles += ["@llvm//prebuilt/runtimes:" + name + "_execution"
                                    for name in ["compiler_rt_linux", "cxxstdlib_linux"]]
                        stage(flags, bundles)
                    else:
                        actions = json.loads(bazel("aquery", *consumer_flags, "deps(set(" + " ".join(targets) + "))", "--output=jsonproto"))
                        for action in actions.get("actions", []):
                            if action["mnemonic"] == "CppCompile":
                                args = action["arguments"]
                                source_file = args[args.index("-c") + 1]
                                # Small host wrappers and header-module PCMs
                                # are built for the consumer, not shipped as
                                # runtime library/symbolizer object code.
                                bootstrap = any(part in source_file for part in ["/tools/internal/", "/tools/case_insensitive_vfs/", "/tools/def_file_generator/"])
                                header_module = source_file.endswith(".cppmap") and "-emit-module" in args
                                host_compile = any(arg.startswith("bazel-out/") and "-exec" in arg for arg in args)
                                # The separate glibc host still generates its
                                # versioned ABI stubs/nonshared support. These
                                # are not any of the catalogued musl, C++ or
                                # compiler-rt/symbolizer implementations.
                                glibc_support = host_compile and any(part in source_file for part in ["/runtimes/glibc/build/", "/3rd_party/libc/glibc/", "glibc_2."])
                                assert source_file in ["clean.cc", "fault.cc"] or bootstrap or header_module or glibc_support, args
                            assert action["mnemonic"] not in ["InternalizeSymbolizerBitcode", "CompileInternalSymbolizerObject", "IsolateSymbolizerPersonality"], action
                print(f"{library}/{variant}: source and downloaded consumers passed", flush=True)
        # Preserve the existing fully static default. The same catalogs supply
        # libc.a and C++ archives without requiring a second runtime profile.
        static_results = []
        for library in (libraries if "default" in variants else []):
            for origin in ["source", "downloaded"]:
                static_flags = [f"--platforms=//:{library}", "-c", "opt", "--@llvm//config:musl_linkage=static",
                                "--@llvm//config:msan=false", source if origin == "source" else strict]
                bazel("build", *static_flags, "//:clean", "//:bootstrap")
                for target, expected in [("//:clean", {"libcxx": "libc++", "libstdcxx": "libstdc++"}[library]), ("//:bootstrap", "bootstrap")]:
                    binary = execution_root / next(line for line in files(static_flags, target) if line.endswith("/" + target.split(":")[1]))
                    assert "INTERP" not in subprocess.check_output(["readelf", "--program-headers", binary], text=True)
                    assert "NEEDED" not in subprocess.check_output(["readelf", "--dynamic", binary], text=True)
                    ran = execute([str(binary)], env=dict(os.environ, PATH=""))
                    assert ran.returncode == 0 and ran.stdout.strip() == expected, (ran.returncode, ran.stdout, ran.stderr)
                    static_results.append({"library": library, "origin": origin, "program": target, "libc_linkage": "static", "passed": True,
                                           "interpreter": False, "dynamic_libraries": False})
                # Unlike library/CRT construction, executable construction must
                # preserve an explicitly configured deployment interpreter.
                loader = deployment_root / library / "default" / origin / f"ld-musl-{cpu}.so.1"
                dynamic_flags = [*static_flags, "--@llvm//config:musl_linkage=dynamic", f"--@llvm//config:musl_dynamic_linker={loader}"]
                bazel("build", *dynamic_flags, "//:bootstrap")
                binary = execution_root / next(line for line in files(dynamic_flags, "//:bootstrap") if line.endswith("/bootstrap"))
                assert f"Requesting program interpreter: {loader}]" in subprocess.check_output(["readelf", "--program-headers", "--wide", binary], text=True)
                ran = execute([str(binary)], env=dict(os.environ, PATH=""))
                assert ran.returncode == 0 and ran.stdout.strip() == "bootstrap", (ran.returncode, ran.stdout, ran.stderr)
                static_results.append({"library": library, "origin": origin, "program": "//:bootstrap", "libc_linkage": "dynamic",
                                       "passed": True, "interpreter": str(loader)})
        (root / "musl-linkage-results.json").write_text(json.dumps(static_results, indent=2) + "\n")
        # The target remains musl (and may be MSan/GNU C++). A real build tool
        # instead uses its native glibc/libc++ execution platform, both before
        # and after runtime download with source fallback disabled.
        execution_results = {}
        for origin in ["source", "downloaded"]:
            active = [*flags, source if origin == "source" else strict]
            bazel("build", *active, "//:execution_probe")
            probe = next(line for line in files(active, "//:execution_probe") if line.endswith("/execution_probe.txt"))
            assert (execution_root / probe).read_text().strip() == "libc++", probe
            tool_files = bazel("cquery", *active, "filter('^//:clean$', deps(//:execution_probe))", "--output=files").splitlines()
            tool = execution_root / next(line for line in tool_files if line.endswith("/clean"))
            assert "libc.so.6" in subprocess.check_output(["readelf", "--dynamic", tool], text=True)
            execution_results[origin] = {"cxx_library": "libc++", "libc": "glibc", "passed": True}
        (root / "musl-execution-results.json").write_text(json.dumps(execution_results, indent=2) + "\n")
        rejected = bazel("cquery", *flags, "--@llvm//config:musl_linkage=static", "--@llvm//config:msan=true",
                         "@llvm//toolchain/args:msan_flags", success=False)
        assert "UNSUPPORTED MSAN CONFIGURATION: static musl libc" in rejected, rejected
        (published / "catalog.json").write_text(json.dumps({"schema_version": 1, "archives": release_entries}, indent=2) + "\n")
        (published / "SHA256.txt").write_text("".join(sorted(
            f"{entry['sha256']}  {Path(urlsplit(entry['url']).path).name}\n"
            for entry in release_entries if (published / Path(urlsplit(entry['url']).path).name).exists())))
        print(f"Verified musl runtimes staged in {published}; independent source/downloaded execution tools passed", flush=True)
    finally:
        server.shutdown()
        server.server_close()
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--llvm-version", required=True)
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--output-dir", type=Path, help="Explicit immutable staging directory; otherwise use a fresh local directory")
    parser.add_argument("--library", action="append", choices=["libcxx", "libstdcxx"])
    parser.add_argument("--variant", action="append", choices=["default", "msan"])
    parser.add_argument("--bazel-option", action="append", default=[])
    parser.add_argument("--msan-startup-attempts", type=int, default=1)
    args = parser.parse_args()
    if platform.system() != "Linux":
        parser.error("Linux is required")
    checkout = Path(__file__).resolve().parents[2]
    root = args.work_dir or Path(tempfile.mkdtemp(prefix="hermetic-musl-integration-"))
    run(checkout, root, args.llvm_version, args.library or ["libcxx", "libstdcxx"],
        args.variant or ["default", "msan"], args.bazel_option, args.msan_startup_attempts, args.output_dir)


if __name__ == "__main__":
    main()
