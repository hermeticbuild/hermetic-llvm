#!/usr/bin/env python3
"""Verify downloaded Mach-O dSYMs, UUIDs, import outputs and standalone lines.

Can cross-build on Linux; that verifies symbol delivery, not Darwin execution.
No assets are uploaded. Run outside Bazel's sandbox with Bazelisk available.
"""

import argparse
import functools
import http.server
import json
import os
from pathlib import Path
import platform
import re
import struct
import subprocess
import tempfile
import threading
import uuid

from produce import merge_catalogs, stage_archive
from symbol_delivery_test import workspace


def materialized_file(execution_root, filename):
    # A later cquery can remove execroot/external links for repositories not
    # used by that query. Inspect the already downloaded repository itself.
    return (execution_root / filename).resolve(strict=True)


def macho_uuid(path, cpu):
    """Inspect thin 64-bit Mach-O load commands without requiring dwarfdump."""
    with path.open("rb") as stream:
        header = stream.read(32)
        assert len(header) == 32, path
        magic, actual_cpu, _subtype, _kind, commands, size, _flags, _reserved = struct.unpack("<8I", header)
        assert magic == 0xFEEDFACF and actual_cpu == {"x86_64": 0x1000007, "aarch64": 0x100000C}[cpu], (path, header)
        assert 32 + size <= path.stat().st_size, (path, size)
        remaining, identifiers = size, []
        for _ in range(commands):
            assert remaining >= 8, (path, remaining)
            command, length = struct.unpack("<2I", stream.read(8))
            assert 8 <= length <= remaining, (path, command, length)
            if command == 0x1B:  # LC_UUID
                assert length == 24, (path, length)
                identifiers.append(str(uuid.UUID(bytes=stream.read(16))))
            else:
                stream.seek(length - 8, 1)
            remaining -= length
        assert remaining == 0 and len(identifiers) == 1, (path, identifiers, remaining)
        return identifiers[0]


def apple_symbolize(object_file, cpu, addresses, locations, *, expect_lines=True):
    """Check the native debugger's line lookup against independently known lines."""
    assert locations, "No runtime-owned source locations to verify"
    command = ["/usr/bin/atos", "-arch", {"aarch64": "arm64", "x86_64": "x86_64"}[cpu],
               "-o", str(object_file), *addresses.splitlines()]
    result = subprocess.run(command, text=True, capture_output=True, timeout=30,
                            env={"PATH": "", "LC_ALL": "C"})
    assert result.returncode == 0, result
    resolved = any("(" + location + ")" in result.stdout for location in locations)
    assert resolved == expect_lines, ("Apple runtime source-line lookup", object_file, expect_lines, result)
    return result.stdout


def run(checkout, root, version, policy, cpu, verify_compiler_rt=False):
    producer, consumer = root / "producer", root / "consumer"
    hidden = root / "producer-hidden"
    if hidden.exists():
        raise ValueError(f"Refusing to overwrite preserved producer evidence: {hidden}")
    root.mkdir(parents=True, exist_ok=True)
    exec_os = {"Linux": "linux", "Darwin": "macos"}[platform.system()]
    exec_cpu = {"arm64": "aarch64", "aarch64": "aarch64", "x86_64": "x86_64"}[platform.machine()]
    common = ["--lockfile_mode=off", "--remote_executor=", "--remote_cache=", "--bes_backend=",
              "--experimental_remote_downloader=", "--symlink_prefix=/", "--jobs=2", "-c", "opt",
              "--@llvm//config:runtimes_optimization_mode=" + policy,
              "--platforms=@llvm//platforms:macos_" + cpu,
              f"--extra_execution_platforms=@llvm//platforms:{exec_os}_{exec_cpu}"]

    def bazel(directory, command, *args):
        invocation = ["bazelisk", "--batch", "--host_jvm_args=-Xmx2g",
                      "--output_base=" + str(directory / "output"), command, *common, *args]
        log = root / "current-bazel.log"
        with log.open("w") as diagnostics:
            result = subprocess.run(invocation, cwd=directory, stdout=subprocess.PIPE, stderr=diagnostics,
                                    text=True, env=dict(os.environ, USE_BAZEL_VERSION="9.3.2"))
        if result.returncode:
            raise AssertionError(repr(invocation) + "\n" + result.stdout + log.read_text())
        return result.stdout

    sources = [":shared"]
    artifacts = [{"name": "debug/probe.shared", "kind": "shared", "path": "lib/libcatalog_darwin_debug.dylib"}]
    if not verify_compiler_rt:
        sources.append("@llvm//runtimes/compiler-rt:sanitizers_headers_include_search_directory")
        artifacts.append({"name": "compiler-rt/sanitizers_headers_include_search_directory", "kind": "directory",
                          "path": "lib/clang/" + version.split(".")[0] + "/include"})
    workspace(producer, checkout, version, f'''load("@llvm//prebuilt/runtimes:defs.bzl", "runtime_bundle")
load("@rules_cc//cc:cc_library.bzl", "cc_library")
load("@llvm//toolchain/runtimes:cc_runtime_shared_library.bzl", "cc_runtime_stage0_shared_library")
cc_library(name = "objects", srcs = ["runtime.cc"])
cc_runtime_stage0_shared_library(name = "shared", deps = [":objects"], shared_lib_name = "libcatalog_darwin_debug.dylib")
runtime_bundle(
    name = "bundle", component = "darwin-debug-probe",
    srcs = {sources!r},
    artifacts = {[json.dumps(artifact) for artifact in artifacts]!r},
    constraint_values = ["@platforms//os:macos", "@platforms//cpu:{cpu}"],
    target_triple = "{cpu}-apple-darwin",
)
''')
    producer.joinpath("runtime.cc").write_text('''extern "C" __attribute__((noinline)) int catalog_darwin_debug_probe(int number) {
  volatile int value = number;
  return value + 1;
}
''')
    source = "--@llvm//config:runtime_allow_download=false"
    print(f"Darwin {cpu}/{policy}: building the runtime and its declared-input dSYM", flush=True)
    bundles = ["//:bundle"] + (["@llvm//prebuilt/runtimes:compiler_rt_darwin"] if verify_compiler_rt else [])
    bazel(producer, "build", source, *bundles)
    producer_exec = Path(bazel(producer, "info", "execution_root").strip())
    manifests = [producer_exec / path for path in bazel(producer, "cquery", source, "set(" + " ".join(bundles) + ")", "--output=files").splitlines()
                 if path.endswith(".tar.gz.json")]
    assert len(manifests) == len(bundles), manifests
    published = root / "staged"
    published.mkdir(exist_ok=True)
    entries = merge_catalogs({"schema_version": 1, "archives": [stage_archive(manifest, published) for manifest in manifests]})["archives"]
    entry = next(entry for entry in entries if entry["component"] == "darwin-debug-probe")
    spec = entry["artifacts"]["debug/probe.shared"]
    assert spec["debug_symbols"] == spec["path"] + ".dSYM", spec

    class Handler(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *_args):
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=published))
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        workspace(consumer, checkout, version, '''load("@llvm//runtimes/prebuilt:defs.bzl", "runtime_alias")
load("@llvm//toolchain/runtimes:cc_runtime_binary.bzl", "cc_runtime_stage0_binary")
genrule(name = "source_must_not_build", outs = ["unavailable.dylib"], cmd = "echo SOURCE_RUNTIME_REBUILT >&2; exit 1", tags = ["manual"])
runtime_alias(name = "probe", actual = ":source_must_not_build", artifact = "debug/probe.shared")
cc_runtime_stage0_binary(name = "consumer", srcs = ["consumer.c"], deps = [":probe"], copts = ["-g0"])
''')
        consumer.joinpath("consumer.c").write_text('extern int catalog_darwin_debug_probe(int);\nint main(void) { return catalog_darwin_debug_probe(41) != 42; }\n')
        local = [dict(entry, url=f"http://127.0.0.1:{server.server_port}/" + entry["url"].rsplit("/", 1)[1]) for entry in entries]
        consumer.joinpath("catalog/index.json").write_text(json.dumps({"schema_version": 1, "archives": local}))
        strict = "--@llvm//config:runtime_allow_source_fallback=false"
        bazel(consumer, "build", strict, "//:consumer")
        consumer_exec = Path(bazel(consumer, "info", "execution_root").strip())
        libraries = bazel(consumer, "cquery", strict, "//:probe", "--output=files").splitlines()
        assert len(libraries) == 1 and "runtime_archive_" in libraries[0], libraries
        library = materialized_file(consumer_exec, libraries[0])
        symbols = Path(str(library) + ".dSYM")
        debug_files = bazel(consumer, "cquery", strict, "//:probe", "--output=files", "--output_groups=runtime_debug_symbols").splitlines()
        assert debug_files and all(".dSYM/Contents/" in path for path in debug_files), debug_files
        assert {materialized_file(consumer_exec, path) for path in debug_files} == {path for path in symbols.rglob("*") if path.is_file()}, debug_files
        runtime_libraries = []
        if verify_compiler_rt:
            compiler_rt = next(entry for entry in entries if entry["component"] == "compiler-rt")
            shared = {name: spec for name, spec in compiler_rt["artifacts"].items() if spec["kind"] == "shared"}
            assert len(shared) == 4, shared
            labels = ["@llvm//runtimes/" + name.replace("/", ":", 1) for name in shared]
            bazel(consumer, "build", strict, *labels)
            runtime_files = bazel(consumer, "cquery", strict, "set(" + " ".join(labels) + ")", "--output=files").splitlines()
            runtime_debug = bazel(consumer, "cquery", strict, "set(" + " ".join(labels) + ")", "--output=files", "--output_groups=runtime_debug_symbols").splitlines()
            for name, spec in shared.items():
                selected = [path for path in runtime_files if path.endswith("/" + spec["path"])]
                assert len(selected) == 1 and "runtime_archive_" in selected[0], (name, selected)
                selected_library = materialized_file(consumer_exec, selected[0])
                expected = set(path for path in Path(str(selected_library) + ".dSYM").rglob("*") if path.is_file())
                assert expected and expected <= {materialized_file(consumer_exec, path) for path in runtime_debug}, (name, runtime_debug)
                runtime_libraries.append((name, selected_library))
        tool_os = "darwin" if exec_os == "macos" else exec_os
        tool_cpu = "amd64" if exec_cpu == "x86_64" else "arm64"
        tools = list(consumer.joinpath("output/external").glob(f"*llvm-toolchain-minimal-{tool_os}-{tool_cpu}/bin"))
        assert len(tools) == 1, tools
        tool_dir = tools[0]
        producer.rename(hidden)

        def tool(name, *args, input=None):
            result = subprocess.run([str(tool_dir / name), *map(str, args)], input=input, cwd=consumer,
                                    text=True, capture_output=True, env={"PATH": "", "LC_ALL": "C", "DEBUGINFOD_URLS": ""})
            assert result.returncode == 0, result
            return result.stdout

        def verify_library(library, function_pattern, line_pattern):
            symbols = Path(str(library) + ".dSYM")
            dwarf = list(symbols.joinpath("Contents/Resources/DWARF").iterdir())
            assert len(dwarf) == 1, dwarf
            library_uuid = macho_uuid(library, cpu)
            assert library_uuid == macho_uuid(dwarf[0], cpu), library
            functions = tool("llvm-nm", "--numeric-sort", library)
            found = re.findall(r"^([0-9a-fA-F]+) [TtWw] " + function_pattern + r"$", functions, re.MULTILINE)
            assert found, (library, function_pattern)
            addresses = "".join(f"0x{int(address, 16) + offset:x}\n" for address in found[:128] for offset in range(0, 32, 4))
            diagnostic = tool("llvm-symbolizer", "--obj=" + str(library), "--inlining=false", input=addresses)
            assert re.search(line_pattern, diagnostic), (library, diagnostic)
            locations = {Path(match.group(1)).name + ":" + match.group(2)
                         for match in re.finditer(r"(?m)^([^\n:]+):([1-9]\d*):\d+$", diagnostic)
                         if re.search(line_pattern, match.group(0))}
            apple_diagnostic = apple_symbolize(dwarf[0], cpu, addresses, locations) if exec_os == "macos" else None
            missing = symbols.with_name(symbols.name + ".hidden")
            symbols.rename(missing)
            try:
                without_symbols = tool("llvm-symbolizer", "--obj=" + str(library), "--inlining=false", input=addresses)
                assert not re.search(line_pattern, without_symbols), (library, without_symbols)
                apple_without = apple_symbolize(library, cpu, addresses, locations, expect_lines=False) if exec_os == "macos" else None
            finally:
                missing.rename(symbols)
            return {"uuid": library_uuid, "diagnostic": diagnostic, "without_symbols_diagnostic": without_symbols,
                    "apple_diagnostic": apple_diagnostic, "apple_without_symbols": apple_without}

        probe = verify_library(library, "_catalog_darwin_debug_probe", r"runtime\.cc:3\b")
        runtime_reports = []
        for name, runtime_library in runtime_libraries:
            family = next(family for family in ["asan", "ubsan", "lsan", "tsan"] if ("clang_rt." + family) in name)
            result = verify_library(runtime_library, "___" + family + r"_\w+", r"compiler-rt/lib/[^\s:]+:[1-9]\d*")
            runtime_reports.append(dict(result, artifact=name))
            print(f"Darwin {cpu}/{policy}: {name} resolves runtime-owned lines with matching dSYM UUID and producer hidden", flush=True)
        report = {"llvm_version": version, "target_cpu": cpu, "execution_cpu": exec_cpu,
                  "runtime_policy": policy, "producer_hidden": True, "target_program_executed": False,
                  **probe, "debug_output_files": debug_files, "compiler_rt": runtime_reports,
                  "archive_checksums": {entry["id"]: entry["sha256"] for entry in entries}}
        root.joinpath("darwin-debug-results.json").write_text(json.dumps(report, indent=2) + "\n")
        print(f"Darwin {cpu}/{policy}: UUIDs match; downloaded dSYM resolves runtime.cc:3 without producer objects; missing dSYM does not", flush=True)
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
    parser.add_argument("--target-cpu", choices=["aarch64", "x86_64"], default="aarch64")
    parser.add_argument("--runtime-optimization", action="append", choices=["optimized", "debug"])
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--verify-compiler-rt", action="store_true", help="Also build/download and inspect all four shared compiler-rt runtime dSYMs")
    args = parser.parse_args()
    checkout = Path(__file__).resolve().parents[2]
    if args.llvm_version not in json.loads(checkout.joinpath("llvm_versions.json").read_text()):
        parser.error("Select an indexed LLVM release")
    root = args.work_dir or Path(tempfile.mkdtemp(prefix="hermetic-runtime-darwin-debug-"))
    for policy in args.runtime_optimization or ["optimized", "debug"]:
        run(checkout, root / policy, args.llvm_version, policy, args.target_cpu, args.verify_compiler_rt)


if __name__ == "__main__":
    main()
