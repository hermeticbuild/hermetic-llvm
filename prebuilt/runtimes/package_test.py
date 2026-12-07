"""Deterministic packaging, path safety and archive/manifest integrity tests."""

import hashlib
import json
from pathlib import Path
import tarfile
import tempfile
import tracemalloc
import unittest
from unittest.mock import patch

from package import package, safe_path


class PackageTest(unittest.TestCase):
    def test_notice_payload_and_manifest_are_standalone(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library, notice = root / "runtime.a", root / "LICENSE"
            library.write_bytes(b"library")
            notice.write_text("Example redistribution notice.\n")
            destination = "licenses/project.LICENSE"
            spec = {"metadata": {"id": "notices", "notices": [destination]},
                    "base_url": "https://example.test", "inputs": [
                        {"source": str(library), "destination": "lib/runtime.a"},
                        {"source": str(notice), "destination": destination},
                    ]}
            entry = package(spec, root / "out.tar.gz", root / "out.json")
            self.assertEqual([destination], entry["notices"])
            with tarfile.open(root / "out.tar.gz") as archive:
                self.assertEqual(notice.read_bytes(), archive.extractfile(destination).read())
                self.assertEqual(0o644, archive.getmember(destination).mode)
                manifest = archive.extractfile("runtime.json").read()
                self.assertEqual([destination], json.loads(manifest)["notices"])
                self.assertNotIn(str(root), manifest.decode())
            for invalid in [["licenses/missing"], [destination, destination], "LICENSE", [False], ["../LICENSE"], ["C:/LICENSE"], ["licenses/LLVM:stream"]]:
                spec["metadata"]["notices"] = invalid
                with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                    package(spec, root / "bad.tar.gz", root / "bad.json")

    def test_dsym_is_adjacent_and_recorded_without_producer_paths(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "producer/runtime.dylib"
            dwarf = root / "producer/runtime.dSYM/Contents/Resources/DWARF/runtime.dylib"
            dwarf.parent.mkdir(parents=True)
            library.write_bytes(b"Mach-O library")
            dwarf.write_bytes(b"standalone DWARF")
            artifact = {"kind": "shared", "path": "lib/runtime.dylib", "debug_symbols": "lib/runtime.dylib.dSYM"}
            spec = {"metadata": {"id": "darwin-debug", "artifacts": {"probe/shared": artifact}},
                    "base_url": "https://example.test", "inputs": [
                        {"source": str(library), "destination": artifact["path"]},
                        {"source": str(root / "producer/runtime.dSYM"), "destination": artifact["debug_symbols"]},
                    ]}
            entry = package(spec, root / "out.tar.gz", root / "out.json")
            self.assertEqual(artifact, entry["artifacts"]["probe/shared"])
            with tarfile.open(root / "out.tar.gz") as archive:
                self.assertEqual(["lib/runtime.dylib", "lib/runtime.dylib.dSYM/Contents/Resources/DWARF/runtime.dylib", "runtime.json"], archive.getnames())
                self.assertEqual(b"standalone DWARF", archive.extractfile(artifact["debug_symbols"] + "/Contents/Resources/DWARF/runtime.dylib").read())
                self.assertNotIn(str(root), archive.extractfile("runtime.json").read().decode())

    def test_memory_is_bounded_for_large_runtime_files(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "runtime.a"
            with library.open("wb") as output:
                block = b"runtime payload\n" * 65536
                for _ in range(16):
                    output.write(block)
            spec = {"metadata": {"id": "large"}, "base_url": "https://example.test", "inputs": [
                {"source": str(library), "destination": "lib/runtime.a"},
            ]}
            tracemalloc.start()
            try:
                package(spec, root / "out.tar.gz", root / "out.json")
                _, peak = tracemalloc.get_traced_memory()
            finally:
                tracemalloc.stop()
            self.assertLess(peak, 6 * 1024 * 1024)
            with tarfile.open(root / "out.tar.gz") as archive:
                self.assertEqual(library.stat().st_size, archive.getmember("lib/runtime.a").size)

    def test_streaming_preserves_existing_archive_bytes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "runtime.a"
            library.write_bytes(b"archive member\x00\x01")
            spec = {"metadata": {"id": "streaming-test", "build_profile": {}},
                    "base_url": "https://example.test", "inputs": [
                        {"source": str(library), "destination": "lib/runtime.a"},
                    ]}
            # Frozen from the original in-memory implementation. Streaming must
            # not change existing immutable runtime assets or their checksums.
            with patch.object(Path, "read_bytes", side_effect=AssertionError("unbounded read")):
                result = package(spec, root / "out.tar.gz", root / "out.json")
            self.assertEqual("c38161c4e971f105a0d83a534bed3474320b48ea7e0a278aa6dcf784e9d12884", result["sha256"])

    def test_duplicate_sources_require_identical_contents_and_permissions(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            first, second = root / "a", root / "b"
            first.write_bytes(b"same")
            second.write_bytes(b"same")
            spec = {"metadata": {"id": "duplicates"}, "base_url": "https://example.test", "inputs": [
                {"source": str(path), "destination": "lib/same.a"} for path in [first, second]
            ]}
            with patch.object(Path, "read_bytes", side_effect=AssertionError("unbounded read")):
                package(spec, root / "out.tar.gz", root / "out.json")
            second.write_bytes(b"diff")
            with self.assertRaisesRegex(ValueError, "conflicting"):
                package(spec, root / "out.tar.gz", root / "out.json")
            second.write_bytes(b"same")
            spec["inputs"][1]["executable"] = True
            with self.assertRaisesRegex(ValueError, "conflicting"):
                package(spec, root / "out.tar.gz", root / "out.json")

    def test_provenance_does_not_change_compatibility(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            library = root / "runtime.a"
            library.write_bytes(b"same runtime")
            spec = {"metadata": {"id": "runtime", "build_profile": {},
                                 "build_provenance": {"bazel_version": "8.5.0"}},
                    "inputs": [{"source": str(library), "destination": "lib/runtime.a"}],
                    "base_url": "https://example.test"}
            first = package(spec, root / "first.tar.gz", root / "first.json")
            spec["metadata"]["build_provenance"] = {"bazel_version": "9.3.2"}
            second = package(spec, root / "second.tar.gz", root / "second.json")
            self.assertEqual(first["compatibility_sha256"], second["compatibility_sha256"])
            self.assertEqual(first["profile_sha256"], second["profile_sha256"])
            self.assertNotEqual(first["provenance_sha256"], second["provenance_sha256"])
            self.assertNotEqual(first["id"], second["id"])
            self.assertNotEqual(first["sha256"], second["sha256"])
            with tarfile.open(root / "second.tar.gz") as archive:
                self.assertEqual(second["build_provenance"], json.load(archive.extractfile("runtime.json"))["build_provenance"])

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
        for invalid in ["", "/absolute", "../outside", "lib/../outside", "lib//x", "./x", "lib/", r"lib\x",
                        "C:/outside", "C:outside", "lib/runtime.a:stream"]:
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
