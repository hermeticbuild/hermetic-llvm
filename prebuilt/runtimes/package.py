#!/usr/bin/env python3
"""Create reproducible, standalone runtime archives and checksummed entries."""

import argparse
import gzip
import hashlib
import io
import json
from pathlib import Path, PurePosixPath
import tarfile


def file_sha256(path):
    """Hash large runtime files without keeping their contents in memory."""
    digest = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def same_contents(first, second):
    """Compare duplicate inputs without caching stat-only equality results."""
    with first.open("rb") as first_stream, second.open("rb") as second_stream:
        while True:
            block = first_stream.read(1024 * 1024)
            if block != second_stream.read(1024 * 1024):
                return False
            if not block:
                return True


def safe_path(value):
    path = PurePosixPath(value)
    if not value or path.is_absolute() or "\\" in value or ":" in value or any(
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
            mode = 0o755 if source.get("executable", False) else 0o644
            if name in payload:
                previous, previous_mode = payload[name]
                if previous_mode != mode or not same_contents(previous, file):
                    raise ValueError(f"conflicting runtime files: {name}")
            else:
                payload[name] = (file, mode)
    if not payload:
        raise ValueError("runtime archive would be empty")
    if "runtime.json" in payload:
        raise ValueError("runtime.json is reserved for runtime archive metadata")

    metadata = dict(spec["metadata"])
    notices = metadata.get("notices", [])
    if not isinstance(notices, list) or any(not isinstance(name, str) for name in notices):
        raise ValueError("runtime notices must be a list of archive paths")
    if len(set(notices)) != len(notices):
        raise ValueError("duplicate runtime notice paths")
    for name in notices:
        safe_path(name)
        if name not in payload:
            raise ValueError(f"runtime notice is missing from the archive: {name}")
    profile = json.dumps(metadata.get("build_profile", {}), sort_keys=True, separators=(",", ":")).encode()
    metadata["profile_sha256"] = hashlib.sha256(profile).hexdigest()
    # Include ABI/library constraints and capabilities too: two GCC/glibc
    # versions may have identical options and target triples, but different libs.
    # Producer identity is provenance, not an ABI requirement. Consumers can
    # use an archive produced by a different supported Bazel version.
    compatibility = json.dumps({key: value for key, value in metadata.items()
                                if key not in ("id", "build_provenance")},
                               sort_keys=True, separators=(",", ":")).encode()
    metadata["compatibility_sha256"] = hashlib.sha256(compatibility).hexdigest()
    provenance = json.dumps(metadata.get("build_provenance", {}), sort_keys=True, separators=(",", ":")).encode()
    metadata["provenance_sha256"] = hashlib.sha256(provenance).hexdigest()
    # Provenance differences still require distinct immutable asset identities.
    identity = json.dumps(metadata, sort_keys=True, separators=(",", ":")).encode()
    metadata["id"] += "-" + hashlib.sha256(identity).hexdigest()[:16]
    # This inventory makes the archive useful to consumers outside this module.
    payload["runtime.json"] = ((json.dumps(metadata, indent=2, sort_keys=True) + "\n").encode(), 0o644)
    with Path(archive_path).open("wb") as raw:
        with gzip.GzipFile(fileobj=raw, mode="wb", filename="", mtime=0) as compressed:
            with tarfile.open(fileobj=compressed, mode="w", format=tarfile.PAX_FORMAT) as archive:
                for name, (content, mode) in sorted(payload.items()):
                    info = tarfile.TarInfo(name)
                    info.mode = mode
                    info.mtime = 0
                    info.uid = info.gid = 0
                    if isinstance(content, bytes):
                        info.size = len(content)
                        archive.addfile(info, io.BytesIO(content))
                    else:
                        info.size = content.stat().st_size
                        with content.open("rb") as stream:
                            archive.addfile(info, stream)
    metadata["sha256"] = file_sha256(archive_path)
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
