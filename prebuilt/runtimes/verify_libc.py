#!/usr/bin/env python3
"""Audit ELF libc dependencies and execute consumers against the requested libc.

For glibc, pass an isolated, matching loader/libc directory, runtime archive
extraction directories via --scan, and clean consumers via --binary. This is
userspace verification, not an old-kernel or minimum-ISA compatibility test.
For musl-static, build consumers using the musl platform before invoking this
helper; the ELF checks alone do not identify which libc was statically linked.
"""

import argparse
import contextlib
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys

from execute import execute


def run(*command):
    return subprocess.run(command, text=True, capture_output=True,
                          env={"PATH": os.defpath, "LC_ALL": "C", "LD_BIND_NOW": "1"}, check=True).stdout


def required_versions(version_info):
    # Definitions exported by a shared library are not requirements on libc.
    needs = version_info.partition("Version needs section")[2]
    return sorted(set(re.findall(r"Name: (GLIBC_[^\s]+)", needs)))


def check_versions(versions, maximum):
    limit = tuple(int(part) for part in maximum.split("."))
    for version in versions:
        suffix = version.removeprefix("GLIBC_")
        if not re.fullmatch(r"\d+(?:\.\d+)+", suffix):
            raise ValueError(f"Non-public or unrecognized glibc requirement: {version}")
        if tuple(int(part) for part in suffix.split(".")) > limit:
            raise ValueError(f"{version} exceeds requested glibc {maximum}")


def elf_files(paths):
    found = set()
    for path in paths:
        if not path.exists():
            raise FileNotFoundError(path)
        for candidate in path.rglob("*") if path.is_dir() else [path]:
            if candidate.is_file():
                with candidate.open("rb") as stream:
                    if stream.read(4) == b"\x7fELF":
                        found.add(candidate.resolve())
    return sorted(found)


def fingerprint(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def execute_consumer(command, *, msan_startup_attempts, libc_dir=None):
    # Keep the machine-readable JSON on stdout, including when Docker needs
    # an explicitly requested retry. Retry notices remain visible on stderr.
    with contextlib.redirect_stdout(sys.stderr):
        env = {"PATH": "", "LC_ALL": "C", "LD_BIND_NOW": "1",
               "MSAN_OPTIONS": "exit_code=86:symbolize=1:external_symbolizer_path=:allow_addr2line=0"}
        if libc_dir is not None:
            env["LD_LIBRARY_PATH"] = str(libc_dir)
        return execute(command, msan_startup_attempts=msan_startup_attempts,
                       env=env)


def verify(args):
    report = {"kind": args.kind, "elf": [], "executed": []}
    consumers = [*args.binary, *args.msan_fault]
    if args.msan_fault and args.kind != "glibc":
        raise ValueError("MSan fault verification requires the supported glibc path")
    if args.msan_fault and not args.direct:
        raise ValueError("MSan fault verification requires --direct with the requested ELF interpreter, so /proc/self/exe identifies the application")
    paths = elf_files([*args.scan, *consumers])
    if not paths or not args.binary:
        raise ValueError("ELF files and at least one clean executable are required")
    if args.kind == "glibc":
        if not args.loader or not args.libc_dir or not args.maximum:
            raise ValueError("glibc requires --loader, --libc-dir and --maximum")
        prefix = [str(args.loader), "--inhibit-cache", "--library-path", str(args.libc_dir)]
        banner = run(*prefix, str(args.libc_dir / "libc.so.6"))
        if not re.search(r"stable release version " + re.escape(args.maximum) + r"[,\s]", banner):
            raise ValueError(f"Requested libc version not running: {banner}")
        report["libc_banner"] = banner.splitlines()[0]
        shipped = {fingerprint(path) for path in elf_files(args.scan)}
        # Audit the actual loaded dependency closure as well as every shipped
        # ELF, so the host's newer libc/C++ library cannot rescue a consumer.
        for binary in consumers:
            if args.direct:
                headers = run("readelf", "--program-headers", "--wide", str(binary))
                interpreter = re.search(r"Requesting program interpreter: ([^\]]+)\]", headers)
                if not interpreter or Path(interpreter[1]).resolve() != args.loader.resolve():
                    raise ValueError(f"Direct execution does not use the requested loader: {binary}: {headers}")
            listing = run(*prefix, "--list", str(binary))
            loaded = [Path(path) for path in re.findall(r"=> (/\S+)", listing)]
            libc = next((path for path in loaded if path.name == "libc.so.6"), None)
            if libc is None or libc.resolve().parent != args.libc_dir.resolve():
                raise ValueError(f"Wrong loaded libc: {listing}")
            for path in loaded:
                paths.extend(elf_files([path]))
                # Bazel imports extracted archives under another path. Match
                # their bytes, not filenames or the host's library search path.
                if path.resolve().parent != args.libc_dir.resolve() and fingerprint(path) not in shipped:
                    raise ValueError(f"Loaded a dependency outside the tested runtime: {path}")
            report.setdefault("loader_lists", {})[str(binary)] = listing
    else:
        prefix = []
    for path in sorted(set(paths)):
        versions = required_versions(run("readelf", "--version-info", "--wide", str(path)))
        if args.kind == "glibc":
            # The selected libc may use GLIBC_PRIVATE internally. Shipped
            # runtimes and applications must never depend on that private ABI.
            if path.parent != args.libc_dir.resolve():
                check_versions(versions, args.maximum)
        else:
            if versions or "INTERP" in run("readelf", "--program-headers", "--wide", str(path)) or "(NEEDED)" in run("readelf", "--dynamic", "--wide", str(path)):
                raise ValueError(f"Not a libc-independent static musl consumer: {path}")
        report["elf"].append({"path": str(path), "sha256": fingerprint(path), "glibc_requirements": versions})
    for binary in consumers:
        command = [str(binary)] if args.direct else [*prefix, str(binary)]
        result = execute_consumer(command, msan_startup_attempts=args.msan_startup_attempts,
                                  libc_dir=args.libc_dir if args.direct else None)
        if binary in args.msan_fault:
            if result.returncode == 0 or "MemorySanitizer: use-of-uninitialized-value" not in result.stderr:
                raise ValueError(f"Missing MSan finding: {binary}: {result.returncode}: {result.stderr}")
            report.setdefault("msan_findings", []).append({"path": str(binary), "returncode": result.returncode, "diagnostic": result.stderr})
        else:
            if result.returncode or result.stdout.strip() != args.expected_output:
                raise ValueError(f"Consumer failed: {binary}: {result.returncode}: {result.stdout!r}: {result.stderr}")
            report["executed"].append({"path": str(binary), "output": result.stdout.strip()})
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kind", choices=["glibc", "musl-static"])
    parser.add_argument("--binary", type=Path, action="append", required=True)
    parser.add_argument("--scan", type=Path, action="append", default=[])
    parser.add_argument("--expected-output", choices=["libc++", "libstdc++"], required=True)
    parser.add_argument("--loader", type=Path)
    parser.add_argument("--libc-dir", type=Path)
    parser.add_argument("--maximum")
    parser.add_argument("--direct", action="store_true", help="Execute ELF files whose interpreter is already set to --loader; preserves sanitizer main-module identity")
    parser.add_argument("--msan-fault", type=Path, action="append", default=[], help="Also require an actual MSan diagnostic from this glibc consumer")
    parser.add_argument("--msan-startup-attempts", type=int, default=1, help="Explicit Docker-only ASLR startup retries; findings never retry")
    print(json.dumps(verify(parser.parse_args()), indent=2))


if __name__ == "__main__":
    main()
