#!/usr/bin/env python3
"""Create reproducible, standalone runtime archives and checksummed entries."""

import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import tarfile


def safe_path(value):
    path = PurePosixPath(value)
    if not value or path.is_absolute() or "\\" in value or any(
        part in ("", ".", "..") for part in value.split("/")
    ):
        raise ValueError(f"unsafe archive path: {value!r}")
    return path.as_posix()


def package(spec, archive_path, manifest_path):
    """Flatten declared Bazel inputs without embedding execroot paths/symlinks."""
    payload = {}
    for source in spec["inputs"]:
        path = Path(source["source"])
        destination = safe_path(source["destination"])
        files = sorted(path.rglob("*")) if path.is_dir() else [path]
        for file in files:
            if file.is_dir():
                continue
            name = destination
            if path.is_dir():
                name += "/" + file.relative_to(path).as_posix()
            name = safe_path(name)
            content = (file.read_bytes(), 0o755 if source.get("executable", False) else 0o644)
            if name in payload and payload[name] != content:
                raise ValueError(f"conflicting runtime files: {name}")
            payload[name] = content
    if not payload:
        raise ValueError("runtime archive would be empty")
    if "runtime.json" in payload:
        raise ValueError("runtime.json is reserved for runtime archive metadata")

    metadata = dict(spec["metadata"])
    profile = json.dumps(metadata.get("build_profile", {}), sort_keys=True, separators=(",", ":")).encode()
    metadata["profile_sha256"] = hashlib.sha256(profile).hexdigest()
    # Include ABI/library constraints and capabilities too: two GCC/glibc
    # versions may have identical options and target triples, but different libs.
    compatibility = json.dumps(metadata, sort_keys=True, separators=(",", ":")).encode()
    metadata["compatibility_sha256"] = hashlib.sha256(compatibility).hexdigest()
    metadata["id"] += "-" + metadata["compatibility_sha256"][:16]
    # This inventory makes the archive useful to consumers outside this module.
    payload["runtime.json"] = ((json.dumps(metadata, indent=2, sort_keys=True) + "\n").encode(), 0o644)
    with Path(archive_path).open("wb") as raw:
        with gzip.GzipFile(fileobj=raw, mode="wb", filename="", mtime=0) as compressed:
            with tarfile.open(fileobj=compressed, mode="w", format=tarfile.PAX_FORMAT) as archive:
                for name, (content, mode) in sorted(payload.items()):
                    info = tarfile.TarInfo(name)
                    info.size = len(content)
                    info.mode = mode
                    info.mtime = 0
                    info.uid = info.gid = 0
                    archive.addfile(info, io.BytesIO(content))
    metadata["sha256"] = hashlib.sha256(Path(archive_path).read_bytes()).hexdigest()
    metadata["url"] = spec["base_url"].rstrip("/") + "/" + metadata["id"] + ".tar.gz"
    Path(manifest_path).write_text(json.dumps(metadata, indent=2, sort_keys=True) + "\n")
    return metadata


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--spec", type=Path, required=True)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    args = parser.parse_args()
    package(json.loads(args.spec.read_text()), args.archive, args.manifest)


if __name__ == "__main__":
    main()
