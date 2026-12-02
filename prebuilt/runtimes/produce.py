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
import tarfile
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
    if file_sha256(archive) != metadata["sha256"]:
        raise ValueError(f"Archive checksum mismatch: {archive}")
    destination = output / Path(urlsplit(metadata["url"]).path).name
    if destination.exists() and file_sha256(destination) != metadata["sha256"]:
        raise ValueError(f"Refusing to overwrite published archive: {destination}")
    if not destination.exists():
        shutil.copyfile(archive, destination)
    return metadata


def file_sha256(path):
    """Bound checksum memory independently of archive size."""
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def verify_elf_cpu(path, cpu):
    """Check an actual ELF header rather than trusting a configured filename."""
    with path.open("rb") as stream:
        header = stream.read(20)
    assert len(header) == 20 and header[:6] == b"\x7fELF\x02\x01", (path, header)
    assert int.from_bytes(header[18:20], "little") == {"x86_64": 62, "aarch64": 183}[cpu], (path, cpu, header)


def retain_binary(binary, destination, root, cpu):
    """Keep verified executable/library bytes before another config replaces them."""
    verify_elf_cpu(binary, cpu)
    destination.parent.mkdir(parents=True, exist_ok=True)
    # Several consumers can load the same read-only Bazel library. Preserve
    # its first verified copy instead of trying to overwrite it, and never
    # silently change bytes already referenced by an earlier receipt.
    if destination.exists():
        if file_sha256(binary) != file_sha256(destination):
            raise ValueError(f"Refusing to replace retained verification bytes: {destination}")
    else:
        shutil.copy2(binary, destination)
    verify_elf_cpu(destination, cpu)
    return {"target_cpu": cpu, "binary_file": str(destination.relative_to(root)),
            "binary_sha256": file_sha256(destination)}


def verify_runtime_notices(path, entry):
    """Keep built-in redistribution data in the real producer/download matrix."""
    notices = entry.get("notices", [])
    expected = {"licenses/" + project + ".LICENSE.TXT"
                for project in ["llvm", "compiler-rt", "libcxx", "libcxxabi", "libunwind"]}
    if any(name.startswith("libstdcxx/") for name in entry["artifacts"]):
        expected |= {"licenses/" + name for name in
                     ["COPYING", "COPYING.LIB", "COPYING.RUNTIME", "COPYING3", "COPYING3.LIB"]}
    if entry["target_triple"].endswith("-musl"):
        expected.add("licenses/COPYRIGHT")
    assert expected <= set(notices), (path, "missing required notices", expected - set(notices))
    assert len(notices) == len(set(notices)), (path, "duplicate notice paths")
    with tarfile.open(path) as archive:
        manifest = json.load(archive.extractfile("runtime.json"))
        assert manifest["notices"] == notices, (path, "manifest/catalog notice mismatch")
        actual = [member.name for member in archive.getmembers() if member.name.startswith("licenses/")]
        assert sorted(actual) == sorted(notices), (path, actual, notices)
        for name in notices:
            member = archive.getmember(name)
            assert member.isfile() and member.size > 0, (path, "empty/non-file notice", name)
            assert archive.extractfile(member).read(1), (path, "unreadable notice", name)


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
        # Clang's ASan module filename is not covered by -ffile-prefix-map.
        # Use the same stable runtime action paths as the integration producer;
        # neither repackaging downloads nor disabling this policy is allowed.
        common = ["--lockfile_mode=off", *args.bazel_option, "--experimental_output_paths=strip",
                  "--@llvm//config:runtime_allow_download=false"]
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
