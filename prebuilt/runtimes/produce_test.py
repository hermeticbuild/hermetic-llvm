"""Catalog publication must not prune versions or replace immutable assets."""

import unittest
import hashlib
import json
from pathlib import Path
import tempfile
from unittest.mock import patch

from produce import main, merge_catalogs, stage_archive


class CatalogTest(unittest.TestCase):
    def test_project_generation_preserves_platform_and_recipe_configuration(self):
        # This verifies CLI forwarding, not executable support for these libcs.
        # Recipe owners still need to validate their actual runtime artifacts.
        cases = [
            (
                ["@llvm//prebuilt/runtimes:compiler_rt_linux", "@llvm//prebuilt/runtimes:cxxstdlib_linux"],
                ["--platforms=//platforms:gnu_2_17_libstdcxx",
                 "--extra_execution_platforms=//platforms:gnu_2_28_libcxx",
                 "--@llvm//config:msan=true",
                 "--@llvm//config:runtime_profile=//profiles:optimized"],
            ),
            (
                ["//runtimes:custom_musl_static_bundle"],
                ["--platforms=//platforms:musl_libcxx",
                 "--extra_execution_platforms=//platforms:gnu_2_28_libcxx",
                 "--features=fully_static_link"],
            ),
        ]
        for bundles, options in cases:
            with self.subTest(bundles=bundles), tempfile.TemporaryDirectory() as directory:
                workspace = Path(directory).resolve()
                output = workspace / "published"
                execution_root = workspace / "execroot"
                manifest = "bazel-out/config/bin/runtime.tar.gz.json"
                entry = {"id": "configured-runtime", "sha256": "a" * 64,
                         "url": "https://example.test/configured-runtime.tar.gz"}
                startup = ["--output_base=" + str(workspace / "build")]
                # Publication policy wins over conflicting requested options.
                requested = options + ["--@llvm//config:runtime_allow_download=true",
                                       "--experimental_output_paths=off"]
                argv = ["produce.py", "--workspace", str(workspace), "--output-dir", str(output)]
                argv += ["--bundle=" + bundle for bundle in bundles]
                argv += ["--bazel-option=" + option for option in requested]
                argv += ["--bazel-startup-option=" + option for option in startup]
                with patch("sys.argv", argv), patch("produce.subprocess.run") as build, \
                     patch("produce.subprocess.check_output", side_effect=[manifest + "\n", str(execution_root) + "\n"]) as query, \
                     patch("produce.stage_archive", return_value=entry) as stage:
                    main()
                source_options = ["--lockfile_mode=off", *requested, "--experimental_output_paths=strip",
                                  "--@llvm//config:runtime_allow_download=false"]
                build.assert_called_once_with(["bazelisk", *startup, "build", *source_options, *bundles],
                                              cwd=workspace, check=True)
                self.assertEqual(["bazelisk", *startup, "cquery", *source_options,
                                  "set(" + " ".join(bundles) + ")", "--output=files"], query.call_args_list[0].args[0])
                stage.assert_called_once_with(execution_root / manifest, output)
                self.assertEqual([entry], json.loads((output / "catalog.json").read_text())["archives"])

    def test_merge_preserves_every_version(self):
        old = {"id": "llvm-23.1.2", "sha256": "a" * 64}
        new = {"id": "llvm-23.1.6", "sha256": "b" * 64}
        result = merge_catalogs({"schema_version": 1, "archives": [old]},
                                  {"schema_version": 1, "archives": [new, old]})
        self.assertEqual([old, new], result["archives"])

    def test_immutable_and_schema_errors(self):
        with self.assertRaisesRegex(ValueError, "Conflicting immutable"):
            merge_catalogs({"schema_version": 1, "archives": [{"id": "same", "sha256": "a"}]},
                             {"schema_version": 1, "archives": [{"id": "same", "sha256": "b"}]})
        for invalid in [{}, {"schema_version": 2, "archives": []}]:
            with self.assertRaises(ValueError):
                merge_catalogs(invalid)

    def test_staging_integrity_and_immutability(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "input.tar.gz"
            archive.write_bytes(b"example archive bytes")
            metadata = {"id": "example", "sha256": hashlib.sha256(archive.read_bytes()).hexdigest(),
                        "url": "https://example.test/published.tar.gz"}
            manifest = root / "input.tar.gz.json"
            manifest.write_text(json.dumps(metadata))
            output = root / "output"
            output.mkdir()
            with patch.object(Path, "read_bytes", side_effect=AssertionError("unbounded read")):
                self.assertEqual(metadata, stage_archive(manifest, output))
                self.assertEqual(metadata, stage_archive(manifest, output))
            self.assertEqual(archive.read_bytes(), (output / "published.tar.gz").read_bytes())
            (output / "published.tar.gz").write_bytes(b"do not replace")
            with self.assertRaisesRegex(ValueError, "Refusing to overwrite"):
                stage_archive(manifest, output)
            archive.write_bytes(b"corrupt")
            with self.assertRaisesRegex(ValueError, "checksum mismatch"):
                stage_archive(manifest, output)


if __name__ == "__main__":
    unittest.main()
