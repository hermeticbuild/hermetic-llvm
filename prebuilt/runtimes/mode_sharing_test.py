#!/usr/bin/env python3
"""Verify byte-identical runtime archives across application compilation modes.

Run outside Bazel's sandbox in a configured consumer or this checkout. This
builds real source archives, verifies their checksums and preserves immutable
staged outputs; it never publishes assets or changes the workspace's catalog.
"""

import argparse
import json
import os
from pathlib import Path
import platform
import subprocess
import tempfile

from produce import merge_catalogs, stage_archive
from execute import add_bazel_resource_arguments, bazel_resource_options


def verify(workspace, work_dir, bundles, policies, startup_options=(), bazel_options=(), jobs=2, jvm_heap="3g"):
    # Unlike generated fixtures, the caller's configured workspace may need its
    # rc files. Explicit startup/command options can refine these defaults.
    startup_defaults, resource_options = bazel_resource_options(jobs, jvm_heap, ignore_rc=False)
    work_dir.mkdir(parents=True, exist_ok=True)
    report = []

    def bazel(command, *args):
        invocation = ["bazelisk", *startup_defaults, *startup_options, command, "--lockfile_mode=off",
                      "--remote_executor=", "--remote_cache=", "--bes_backend=", "--experimental_remote_downloader=",
                      *resource_options, *bazel_options, *args]
        with (work_dir / "current-bazel.log").open("w") as diagnostic:
            result = subprocess.run(invocation, cwd=workspace, stdout=subprocess.PIPE,
                                    stderr=diagnostic, text=True,
                                    env=dict(os.environ, USE_BAZEL_VERSION="9.3.2"))
        if result.returncode:
            raise AssertionError(repr(invocation) + "\n" + (work_dir / "current-bazel.log").read_text())
        return result.stdout

    execution_root = Path(bazel("info", "execution_root").strip())
    for policy in policies:
        baseline = None
        for mode in ["fastbuild", "opt", "dbg"]:
            flags = ["-c", mode, "--@llvm//config:runtime_allow_download=false",
                     "--@llvm//config:runtimes_optimization_mode=" + policy]
            print(f"{policy}/{mode}: building source runtime bundles", flush=True)
            bazel("build", *flags, *bundles)
            manifests = []
            for bundle in bundles:
                files = bazel("cquery", *flags, bundle, "--output=files").splitlines()
                selected = [execution_root / name for name in files if name.endswith(".tar.gz.json")]
                assert len(selected) == 1, (bundle, selected)
                manifests.extend(selected)
            entries = []
            for manifest in manifests:
                entry = stage_archive(manifest, work_dir)
                profile = entry["build_profile"]
                effective = "dbg" if policy == "debug" else "opt"
                assert profile["compilation_mode"] == effective, entry
                assert profile["native_options"]["strip"] == "never", entry
                assert entry["build_provenance"]["runtime_compilation_mode"] == effective, entry
                entries.append(entry)
            # Equivalent native target/execution recipes must reuse one source
            # archive. Every requested recipe above is queried independently.
            unique = merge_catalogs({"schema_version": 1, "archives": entries})
            actual = {entry["id"]: entry for entry in unique["archives"]}
            if baseline is None:
                baseline = actual
            assert actual == baseline, (policy, mode, baseline, actual)
            report.append({"policy": policy, "application_mode": mode, "passed": True,
                           "requested_bundles": len(bundles), "unique_archives": len(actual),
                           "archives": {key: value["sha256"] for key, value in actual.items()}})
            (work_dir / "mode-sharing-results.json").write_text(json.dumps(report, indent=2) + "\n")
            print(f"{policy}/{mode}: {len(actual)} byte-identical archive(s), including provenance", flush=True)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    add_bazel_resource_arguments(parser)
    parser.add_argument("--workspace", type=Path, default=Path.cwd())
    parser.add_argument("--work-dir", type=Path)
    parser.add_argument("--bundle", action="append")
    parser.add_argument("--runtime-optimization", action="append", choices=["optimized", "debug"])
    parser.add_argument("--bazel-startup-option", action="append", default=[])
    parser.add_argument("--bazel-option", action="append", default=[])
    args = parser.parse_args()
    if platform.system() == "Linux":
        cpu = {"arm64": "aarch64", "aarch64": "aarch64", "x86_64": "x86_64"}[platform.machine()]
        native = "@llvm//platforms:linux_" + cpu
        # Bazel's generic host platform need not declare a libc or C++ library.
        # The producer requires both; explicit user platforms take precedence.
        if not any(option.startswith("--platforms") for option in args.bazel_option):
            args.bazel_option.append("--platforms=" + native)
        if not any(option.startswith("--extra_execution_platforms") for option in args.bazel_option):
            args.bazel_option.append("--extra_execution_platforms=" + native)
    if not args.bundle:
        if platform.system() == "Darwin":
            args.bundle = ["@llvm//prebuilt/runtimes:compiler_rt_darwin",
                           "@llvm//prebuilt/runtimes:compiler_rt_darwin_execution"]
        elif platform.system() == "Linux":
            args.bundle = ["@llvm//prebuilt/runtimes:" + component + suffix
                           for component in ["compiler_rt_linux", "cxxstdlib_linux"]
                           for suffix in ["", "_execution"]]
        else:
            parser.error("Pass explicit --bundle recipes on this platform")
    root = args.work_dir or Path(tempfile.mkdtemp(prefix="hermetic-runtime-mode-sharing-"))
    print(f"Mode-sharing evidence: {root}", flush=True)
    verify(args.workspace.resolve(), root, args.bundle,
           args.runtime_optimization or ["optimized", "debug"],
           args.bazel_startup_option, args.bazel_option, jobs=args.jobs, jvm_heap=args.jvm_heap)


if __name__ == "__main__":
    main()
