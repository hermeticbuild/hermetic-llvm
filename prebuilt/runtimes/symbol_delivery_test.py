#!/usr/bin/env python3
"""Verify runtime-owned source lines survive a real archive/HTTP round trip.

Linux-only integration test. A separately compiled static/shared library makes
the invalid access; the consuming program has no debug information. The entire
producer workspace is hidden during execution, and external symbolizers and
debuginfod environment settings are unavailable. No files are published.
"""

import argparse
import functools
import http.server
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import tarfile
import tempfile
import threading

from produce import merge_catalogs, stage_archive


RUNTIME_SOURCE = '''extern "C" __attribute__((noinline))
int catalog_symbol_probe_read(volatile char* memory, int offset) {
  return memory[offset];
}
'''

CONSUMER_SOURCE = '''#include <stdlib.h>
extern int catalog_symbol_probe_read(volatile char*, int);
int main(int argc, char** argv) {
  (void)argv;
  char* memory = malloc(1);
  int result = catalog_symbol_probe_read(memory, argc);
  free(memory);
  return result;
}
'''


def workspace(root, checkout, version, build):
    module = root / "MODULE.bazel"
    if module.exists() and not module.read_text().startswith('module(name = "runtime_symbols")'):
        raise ValueError(f"Refusing to overwrite a non-test workspace: {root}")
    root.mkdir(parents=True, exist_ok=True)
    module.write_text(f'''module(name = "runtime_symbols")
bazel_dep(name = "llvm", version = "0.0.0")
bazel_dep(name = "rules_cc", version = "0.2.28")
local_path_override(module_name = "llvm", path = {str(checkout)!r})
llvm = use_extension("@llvm//extensions:llvm.bzl", "llvm")
llvm.version(llvm_version = {version!r})
use_repo(llvm, "llvm-project")
prebuilts = use_extension("@llvm//extensions:runtime_prebuilts.bzl", "runtime_prebuilts")
prebuilts.index(file = "//catalog:index.json", inherit = False)
use_repo(prebuilts, "runtime_prebuilts")
toolchains = use_extension("@llvm//extensions:toolchain.bzl", "toolchain")
use_repo(toolchains, "llvm_toolchains")
register_toolchains("@llvm_toolchains//:all")
''')
    root.joinpath("BUILD.bazel").write_text(build)
    root.joinpath("catalog").mkdir(exist_ok=True)
    root.joinpath("catalog/BUILD.bazel").write_text('exports_files(["index.json"])\n')
    root.joinpath("catalog/index.json").write_text('{"schema_version": 1, "archives": []}\n')


def run(checkout, root, version, policy, baseline_manifests=(), bazel_options=()):
    hidden = root / "producer-hidden"
    if hidden.exists():
        raise ValueError(f"Refusing to overwrite preserved producer evidence: {hidden}")
    root.mkdir(parents=True, exist_ok=True)
    cpu = {"aarch64": "aarch64", "arm64": "aarch64", "x86_64": "x86_64"}[platform.machine()]
    producer, consumer = root / "producer", root / "consumer"
    common = ["--lockfile_mode=off", *bazel_options, "--remote_executor=", "--remote_cache=", "--bes_backend=",
              "--experimental_remote_downloader=", "--symlink_prefix=/", "--jobs=4",
              "--platforms=@llvm//platforms:linux_" + cpu,
              "--extra_execution_platforms=@llvm//platforms:linux_" + cpu,
              "--@llvm//config:asan=true", "--@llvm//config:runtimes_optimization_mode=" + policy,
              "-c", "opt", "--strip=never"]

    # Bazel can replace or remove a manifest while another fixture builds a
    # different configuration. Freeze completed baseline assets before the
    # potentially lengthy producer build, not after it.
    published = root / "staged"
    published.mkdir(exist_ok=True)
    baseline = [stage_archive(Path(path), published) for path in baseline_manifests
                if json.loads(Path(path).read_text())["build_profile"]["optimization"] == policy]

    def bazel(directory, command, *args):
        invocation = ["bazelisk", "--batch", "--host_jvm_args=-Xmx2g",
                      "--output_base=" + str(directory / "output"), command, *common, *args]
        log = root / "current-bazel.log"
        with log.open("w") as diagnostics:
            result = subprocess.run(invocation, cwd=directory, text=True, stdout=subprocess.PIPE,
                                    stderr=diagnostics, env=dict(os.environ, USE_BAZEL_VERSION="9.3.2"))
        if result.returncode:
            raise AssertionError(repr(invocation) + "\n" + result.stdout + log.read_text())
        return result.stdout

    workspace(producer, checkout, version, f'''load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@llvm//prebuilt/runtimes:defs.bzl", "runtime_bundle")
load("@llvm//toolchain/runtimes:cc_runtime_static_library.bzl", "cc_runtime_stage0_cxxstdlib_static_library")
load("@llvm//toolchain/runtimes:cc_runtime_shared_library.bzl", "cc_runtime_stage0_cxxstdlib_shared_library")
cc_library(name = "objects", srcs = ["symbol_runtime.cc"])
cc_runtime_stage0_cxxstdlib_static_library(name = "source_static", deps = [":objects"])
# The probe has a C ABI and no C++ runtime dependencies. Like the static
# variant it inherits ASan instrumentation; the consumer supplies compiler-rt.
cc_runtime_stage0_cxxstdlib_shared_library(name = "source_shared", deps = [":objects"], shared_lib_name = "libcatalog_symbol_probe.so")
runtime_bundle(
    name = "symbols_bundle",
    component = "symbol-delivery-probe",
    srcs = [":source_static", ":source_shared"],
    artifacts = [
        '{{"name":"symbols/probe.static","kind":"static","path":"lib/libcatalog_symbol_probe.a"}}',
        '{{"name":"symbols/probe.shared","kind":"shared","path":"lib/libcatalog_symbol_probe.so"}}',
    ],
    target_triple = "{cpu}-unknown-linux-gnu",
    constraint_values = ["@platforms//os:linux", "@platforms//cpu:{cpu}", "@llvm//constraints/libc:gnu.2.28"],
    supported_features = ["asan"],
    required_features = ["asan"],
    notice_files = ["@llvm-project//:runtime_notice_files"],
)
''')
    producer.joinpath("symbol_runtime.cc").write_text(RUNTIME_SOURCE)
    source = "--@llvm//config:runtime_allow_download=false"
    bundles = ["//:symbols_bundle"]
    if not baseline:
        bundles += ["@llvm//prebuilt/runtimes:compiler_rt_linux", "@llvm//prebuilt/runtimes:cxxstdlib_linux"]
    print(f"{version}/{cpu}/{policy}: compiling the runtime-owned symbol probe", flush=True)
    bazel(producer, "build", source, *bundles)
    execution_root = Path(bazel(producer, "info", "execution_root").strip())
    manifests = []
    for bundle in bundles:
        files = bazel(producer, "cquery", source, bundle, "--output=files").splitlines()
        selected = [execution_root / name for name in files if name.endswith(".tar.gz.json")]
        assert len(selected) == 1, (bundle, selected)
        manifests.extend(selected)
    entries = merge_catalogs({"schema_version": 1,
                             "archives": baseline + [stage_archive(path, published) for path in manifests]})["archives"]
    assert {"compiler-rt", "cxxstdlib", "symbol-delivery-probe"} <= {entry["component"] for entry in entries}, entries
    assert any(entry["component"] == "cxxstdlib" and "asan" in entry["features"]["required"] for entry in entries), entries

    class Handler(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *_args):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=published))
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        workspace(consumer, checkout, version, '''load("@rules_cc//cc:cc_binary.bzl", "cc_binary")
load("@llvm//runtimes/prebuilt:defs.bzl", "runtime_alias")
genrule(name = "source_must_not_build", outs = ["unavailable.a"], cmd = "echo SOURCE_RUNTIME_REBUILT >&2; exit 1", tags = ["manual"])
runtime_alias(name = "probe_static", actual = ":source_must_not_build", artifact = "symbols/probe.static")
runtime_alias(name = "probe_shared", actual = ":source_must_not_build", artifact = "symbols/probe.shared")
cc_binary(name = "fault_static", srcs = ["consumer.c"], copts = ["-g0"], deps = [":probe_static"])
cc_binary(name = "fault_shared", srcs = ["consumer.c"], copts = ["-g0"], deps = [":probe_shared"])
''')
        consumer.joinpath("consumer.c").write_text(CONSUMER_SOURCE)
        local = [dict(entry, url=f"http://127.0.0.1:{server.server_port}/" + entry["url"].rsplit("/", 1)[1]) for entry in entries]
        consumer.joinpath("catalog/index.json").write_text(json.dumps({"schema_version": 1, "archives": local}))
        strict = "--@llvm//config:runtime_allow_source_fallback=false"
        targets = ["//:fault_static", "//:fault_shared"]
        bazel(consumer, "build", strict, *targets)
        selected = bazel(consumer, "cquery", strict, "set(//:probe_static //:probe_shared)", "--output=files").splitlines()
        assert len(selected) == 2 and all("runtime_archive_" in path for path in selected), selected
        files = bazel(consumer, "cquery", strict, "set(" + " ".join(targets) + ")", "--output=files").splitlines()
        consumer_exec = Path(bazel(consumer, "info", "execution_root").strip())
        notice_files = bazel(consumer, "cquery", strict, "set(//:probe_static //:probe_shared)",
                             "--output=files", "--output_groups=runtime_notices").splitlines()
        probe_entry = next(entry for entry in entries if entry["component"] == "symbol-delivery-probe")
        assert len(notice_files) == len(probe_entry["notices"]), (notice_files, probe_entry)
        expected = {}
        with tarfile.open(published / (probe_entry["id"] + ".tar.gz")) as archive:
            for name in probe_entry["notices"]:
                expected[Path(name).name] = archive.extractfile(name).read()
        assert {name + ".LICENSE.TXT" for name in ["llvm", "compiler-rt", "libcxx", "libcxxabi", "libunwind"]} <= expected.keys(), expected
        for filename in notice_files:
            path = consumer_exec / filename
            if not path.exists() and filename.startswith("external/"):
                path = consumer / "output/external" / filename.removeprefix("external/")
            assert path.read_bytes() == expected[path.name], path
        assert not consumer.joinpath("symbol_runtime.cc").exists()
        producer.rename(hidden)
        report = {"llvm_version": version, "cpu": cpu, "runtime_policy": policy,
                  "producer_workspace_hidden": True, "consumer_debug_info": False,
                  "notice_files_verified": sorted(expected),
                  "archive_checksums": {entry["id"]: entry["sha256"] for entry in entries},
                  "executions": []}
        for name in ["fault_static", "fault_shared"]:
            binary = consumer_exec / next(path for path in files if path.startswith("bazel-out/") and path.endswith("/" + name))
            result = subprocess.run([str(binary)], cwd=consumer, text=True, capture_output=True,
                                    env={"PATH": "", "LC_ALL": "C", "ASAN_OPTIONS":
                                         "detect_leaks=0:symbolize=1:external_symbolizer_path=:allow_addr2line=0"})
            assert result.returncode != 0 and "AddressSanitizer: heap-buffer-overflow" in result.stderr, result
            assert "catalog_symbol_probe_read" in result.stderr and re.search(r"symbol_runtime\.cc:3\b", result.stderr), result.stderr
            assert "consumer.c:" not in result.stderr, result.stderr
            report["executions"].append({"program": name, "returncode": result.returncode, "diagnostic": result.stderr})
            print(f"{policy}/{name}: downloaded runtime resolves symbol_runtime.cc:3 without producer files or external tools", flush=True)
        root.joinpath("symbols-results.json").write_text(json.dumps(report, indent=2) + "\n")
        return report
    finally:
        try:
            if hidden.exists():
                hidden.rename(producer)
        finally:
            server.shutdown()
            server.server_close()
            thread.join()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--llvm-version", required=True)
    parser.add_argument("--runtime-optimization", action="append", choices=["optimized", "debug"])
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--baseline-manifest", type=Path, action="append", default=[],
                        help="Reuse locally built baseline archives for a matching runtime policy")
    parser.add_argument("--bazel-option", action="append", default=[])
    args = parser.parse_args()
    if platform.system() != "Linux":
        parser.error("Linux is required; this does not establish Darwin dSYM delivery")
    checkout = Path(__file__).resolve().parents[2]
    if args.llvm_version not in json.loads(checkout.joinpath("llvm_versions.json").read_text()):
        parser.error("Select an indexed LLVM release")
    work = args.work_dir or Path(tempfile.mkdtemp(prefix="hermetic-runtime-symbols-"))
    print(f"Symbol-delivery evidence: {work}", flush=True)
    for policy in args.runtime_optimization or ["optimized", "debug"]:
        run(checkout, work / policy, args.llvm_version, policy, args.baseline_manifest, args.bazel_option)


if __name__ == "__main__":
    main()
