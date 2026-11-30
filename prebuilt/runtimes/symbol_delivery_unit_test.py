"""Fixture safety checks; these do not claim runtime symbolization coverage."""

import hashlib
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from symbol_delivery_test import run, workspace


class SymbolDeliveryFixtureTest(unittest.TestCase):
    def test_preserved_producer_is_rejected_before_bazel_or_http_starts(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            marker = root / "producer-hidden/evidence"
            marker.parent.mkdir()
            marker.write_text("preserve me")
            with patch("symbol_delivery_test.subprocess.run") as build, \
                 patch("symbol_delivery_test.http.server.ThreadingHTTPServer") as server:
                with self.assertRaisesRegex(ValueError, "preserved producer evidence"):
                    run(Path("/unused"), root, "23.1.6", "optimized")
            build.assert_not_called()
            server.assert_not_called()
            self.assertEqual("preserve me", marker.read_text())
            self.assertFalse((root / "producer").exists())

    def test_preserves_non_test_workspace(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            module = root / "MODULE.bazel"
            module.write_text('module(name = "existing_project")\n')
            with self.assertRaisesRegex(ValueError, "non-test workspace"):
                workspace(root, root, "23.1.6", "")
            self.assertEqual('module(name = "existing_project")\n', module.read_text())
            self.assertFalse(root.joinpath("BUILD.bazel").exists())

    def test_freezes_baselines_before_producer_can_replace_them(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            manifests = []
            for component in ["compiler-rt", "cxxstdlib"]:
                archive = root / (component + ".tar.gz")
                archive.write_bytes(component.encode())
                manifest = root / (component + ".tar.gz.json")
                manifest.write_text(json.dumps({
                    "id": component,
                    "sha256": hashlib.sha256(component.encode()).hexdigest(),
                    "url": "https://example.test/" + component + ".tar.gz",
                    "build_profile": {"optimization": "optimized"},
                }))
                manifests.append(manifest)
            fixture = root / "fixture"

            def producer_started(*_args, **_kwargs):
                for manifest in manifests:
                    archive = Path(str(manifest).removesuffix(".json"))
                    self.assertEqual(archive.read_bytes(), fixture.joinpath("staged", archive.name).read_bytes())
                    # Simulate the original Bazel output disappearing while
                    # the lengthy producer build is running.
                    archive.unlink()
                    manifest.unlink()
                raise RuntimeError("producer boundary reached")

            with patch("symbol_delivery_test.platform.machine", return_value="x86_64"), \
                 patch("symbol_delivery_test.subprocess.run", side_effect=producer_started), \
                 self.assertRaisesRegex(RuntimeError, "producer boundary reached"):
                run(root, fixture, "23.1.6", "optimized", manifests)


if __name__ == "__main__":
    unittest.main()
