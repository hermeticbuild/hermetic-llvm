"""Deterministic packaging, path safety and archive/manifest integrity tests."""

import hashlib
import json
from pathlib import Path
import tarfile
import tempfile
import unittest

from package import package, safe_path


class PackageTest(unittest.TestCase):
    def test_loader_is_executable_without_preserving_host_permissions(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            loader = root / "libc.so"
            loader.write_bytes(b"ELF loader")
            loader.chmod(0o400)
            spec = {"metadata": {"id": "musl"}, "base_url": "https://example.test", "inputs": [
                {"source": str(loader), "destination": "lib/libc.so", "executable": True},
            ]}
            package(spec, root / "out.tar.gz", root / "out.json")
            with tarfile.open(root / "out.tar.gz") as archive:
                self.assertEqual(0o755, archive.getmember("lib/libc.so").mode)
                self.assertEqual(0o644, archive.getmember("runtime.json").mode)

    def test_paths(self):
        self.assertEqual("include/c++/v1/vector", safe_path("include/c++/v1/vector"))
        for invalid in ["", "/absolute", "../outside", "lib/../outside", "lib//x", "./x", "lib/", r"lib\x"]:
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                safe_path(invalid)

    def test_reproducible_and_checked(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            headers = root / "headers"
            headers.mkdir()
            (headers / "vector").write_text("header\n")
            library = root / "runtime.a"
            library.write_bytes(b"runtime archive\x00\x01")
            metadata = {"id": "test", "build_profile": {"options": {"copts": ["-O3", "-g"]}}}
            spec = {"metadata": metadata, "base_url": "https://example.test/runtimes/", "inputs": [
                {"source": str(library), "destination": "lib/runtime.a"},
                {"source": str(headers), "destination": "include/c++/v1"},
            ]}
            first = package(spec, root / "first.tar.gz", root / "first.json")
            spec["inputs"].reverse()
            second = package(spec, root / "second.tar.gz", root / "second.json")
            self.assertEqual((root / "first.tar.gz").read_bytes(), (root / "second.tar.gz").read_bytes())
            self.assertEqual(first["sha256"], second["sha256"])
            self.assertEqual(first["sha256"], hashlib.sha256((root / "first.tar.gz").read_bytes()).hexdigest())
            with tarfile.open(root / "first.tar.gz") as archive:
                self.assertEqual(["include/c++/v1/vector", "lib/runtime.a", "runtime.json"], archive.getnames())
                self.assertEqual(library.read_bytes(), archive.extractfile("lib/runtime.a").read())
                embedded = json.load(archive.extractfile("runtime.json"))
                self.assertEqual(metadata["build_profile"], embedded["build_profile"])
                self.assertEqual(first["id"], embedded["id"])
                self.assertEqual(64, len(embedded["profile_sha256"]))
                for entry in archive:
                    self.assertEqual(0, entry.mtime)
                    self.assertEqual(0, entry.uid)

    def test_conflicting_inputs_and_empty_archive(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            first, second = root / "a", root / "b"
            first.write_text("one")
            second.write_text("two")
            spec = {"metadata": {}, "base_url": "https://example.test", "inputs": []}
            with self.assertRaisesRegex(ValueError, "empty"):
                package(spec, root / "out.tar.gz", root / "out.json")
            spec["inputs"] = [{"source": str(p), "destination": "lib/same.a"} for p in [first, second]]
            with self.assertRaisesRegex(ValueError, "conflicting"):
                package(spec, root / "out.tar.gz", root / "out.json")
            spec["inputs"] = [{"source": str(first), "destination": "runtime.json"}]
            with self.assertRaisesRegex(ValueError, "reserved"):
                package(spec, root / "out.tar.gz", root / "out.json")

    def test_library_abi_versions_have_distinct_identities(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "libstdc++.a"
            source.write_bytes(b"library")
            spec = {"metadata": {"id": "same-bundle", "build_profile": {}, "constraint_values": []},
                    "inputs": [{"source": str(source), "destination": "lib/libstdc++.a"}],
                    "base_url": "https://example.test"}
            first = package(spec, root / "first.tar.gz", root / "first.json")
            spec["metadata"]["constraint_values"] = ["@llvm//constraints/cxxstdlib:libstdcxx.15.2.0"]
            second = package(spec, root / "second.tar.gz", root / "second.json")
            self.assertEqual(first["profile_sha256"], second["profile_sha256"])
            self.assertNotEqual(first["id"], second["id"])
            self.assertNotEqual(first["compatibility_sha256"], second["compatibility_sha256"])


if __name__ == "__main__":
    unittest.main()
