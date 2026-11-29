#!/usr/bin/env python3
"""Build source runtimes and stage immutable archives plus a mergeable catalog.

This stages local files only. It does not create a release or upload anything.
"""

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
from urllib.parse import urlsplit


def merge_catalogs(*catalogs):
    """Preserve existing releases; reject conflicting identities, never prune."""
    entries = {}
    for catalog in catalogs:
        if catalog.get("schema_version") != 1 or not isinstance(catalog.get("archives"), list):
            raise ValueError("Expected a schema_version 1 runtime catalog")
        for entry in catalog["archives"]:
            identity = entry["id"]
            if identity in entries and entries[identity] != entry:
                raise ValueError(f"Conflicting immutable runtime archive: {identity}")
            entries[identity] = entry
    return {"schema_version": 1, "archives": [entries[key] for key in sorted(entries)]}


def stage_archive(manifest, output):
    """Verify before staging; never overwrite an immutable asset with new bytes."""
    metadata = json.loads(manifest.read_text())
    archive = Path(str(manifest).removesuffix(".json"))
    content = archive.read_bytes()
    if hashlib.sha256(content).hexdigest() != metadata["sha256"]:
        raise ValueError(f"Archive checksum mismatch: {archive}")
    destination = output / Path(urlsplit(metadata["url"]).path).name
    if destination.exists() and destination.read_bytes() != content:
        raise ValueError(f"Refusing to overwrite published archive: {destination}")
    if not destination.exists():
        shutil.copyfile(archive, destination)
    return metadata


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--workspace", type=Path, default=Path.cwd())
    parser.add_argument("--llvm-version", help="Create a consumer workspace selecting this indexed LLVM release")
    parser.add_argument("--bundle", action="append", required=True, help="runtime_bundle target label, repeatable")
    parser.add_argument("--bazel-option", action="append", default=[])
    parser.add_argument("--bazel-startup-option", action="append", default=[])
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--merge", action="append", type=Path, default=[])
    parser.add_argument("--bazel", default="bazelisk")
    args = parser.parse_args()
    workspace = args.workspace.resolve()
    with tempfile.TemporaryDirectory(prefix="hermetic-runtime-producer-") as temporary:
        if args.llvm_version:
            checkout = Path(__file__).resolve().parents[2]
            if args.llvm_version not in json.loads(checkout.joinpath("llvm_versions.json").read_text()):
                raise ValueError(f"Not an indexed LLVM release: {args.llvm_version!r}")
            workspace = Path(temporary)
            workspace.joinpath(".bazelversion").write_text(checkout.joinpath(".bazelversion").read_text())
            workspace.joinpath("MODULE.bazel").write_text(f'''module(name = "runtime_publisher")
bazel_dep(name = "llvm", version = "0.0.0")
local_path_override(module_name = "llvm", path = {str(checkout)!r})
llvm = use_extension("@llvm//extensions:llvm.bzl", "llvm")
llvm.version(llvm_version = {args.llvm_version!r})
use_repo(llvm, "llvm-project")
toolchains = use_extension("@llvm//extensions:toolchain.bzl", "toolchain")
use_repo(toolchains, "llvm_toolchains")
register_toolchains("@llvm_toolchains//:all")
''')
        common = ["--lockfile_mode=off", *args.bazel_option, "--@llvm//config:runtime_allow_download=false"]
        bazel = [args.bazel, *args.bazel_startup_option]
        subprocess.run([*bazel, "build", *common, *args.bundle], cwd=workspace, check=True)
        files = subprocess.check_output([*bazel, "cquery", *common,
                                         "set(" + " ".join(args.bundle) + ")", "--output=files"],
                                        cwd=workspace, text=True).splitlines()
        execution_root = Path(subprocess.check_output([*bazel, "info", "execution_root"],
                                                      cwd=workspace, text=True).strip())
        args.output_dir.mkdir(parents=True, exist_ok=True)
        entries = []
        for filename in files:
            if not filename.endswith(".tar.gz.json"):
                continue
            manifest = execution_root / filename
            entries.append(stage_archive(manifest, args.output_dir))
        if not entries:
            raise ValueError("No runtime bundle manifests were produced")
        catalogs = [json.loads(path.read_text()) for path in args.merge]
        previous = args.output_dir / "catalog.json"
        if previous.exists():
            catalogs.append(json.loads(previous.read_text()))
        merged = merge_catalogs(*catalogs, {"schema_version": 1, "archives": entries})
        previous.write_text(json.dumps(merged, sort_keys=True, indent=2) + "\n")
        checksums = [f"{entry['sha256']}  {Path(urlsplit(entry['url']).path).name}\n"
                     for entry in merged["archives"]
                     if args.output_dir.joinpath(Path(urlsplit(entry["url"]).path).name).exists()]
        args.output_dir.joinpath("SHA256.txt").write_text("".join(sorted(checksums)))
        print(f"Staged {len(entries)} runtime archive(s) and catalog in {args.output_dir}")


if __name__ == "__main__":
    main()
