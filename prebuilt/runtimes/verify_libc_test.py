import contextlib
import io
import unittest
from unittest import mock
from pathlib import Path
import tempfile
from types import SimpleNamespace

from verify_libc import check_versions, elf_files, execute_consumer, fingerprint, required_versions, verify


class GlibcVersionTest(unittest.TestCase):
    def test_only_imported_versions_are_requirements(self):
        self.assertEqual(required_versions('''Version definition section:
  Name: GLIBC_99.0
Version needs section '.gnu.version_r':
  Name: GLIBC_2.9
  Name: GLIBC_2.17
  Name: GLIBC_2.9
'''), ["GLIBC_2.17", "GLIBC_2.9"])

    def test_numeric_baseline_comparison(self):
        check_versions(["GLIBC_2.9", "GLIBC_2.17"], "2.17")
        with self.assertRaisesRegex(ValueError, "exceeds"):
            check_versions(["GLIBC_2.18"], "2.17")
        with self.assertRaisesRegex(ValueError, "exceeds"):
            check_versions(["GLIBC_2.17.1"], "2.17")

    def test_private_and_new_loader_requirements_rejected(self):
        for version in ["GLIBC_PRIVATE", "GLIBC_ABI_DT_RELR"]:
            with self.subTest(version=version), self.assertRaises(ValueError):
                check_versions([version], "2.17")

    def test_archive_identity_is_content_not_basename_or_location(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            original = root / "packaged.so"
            imported = root / "imported.so"
            original.write_bytes(b"\x7fELFpackaged runtime")
            imported.write_bytes(original.read_bytes())
            self.assertEqual(fingerprint(original), fingerprint(imported))
            imported.write_bytes(b"\x7fELFsystem runtime")
            self.assertNotEqual(fingerprint(original), fingerprint(imported))

    def test_missing_scan_is_not_silently_ignored(self):
        with tempfile.TemporaryDirectory() as temporary:
            with self.assertRaises(FileNotFoundError):
                elf_files([Path(temporary) / "missing"])

    def test_retry_notices_do_not_corrupt_json_stdout(self):
        stdout, stderr = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            with mock.patch("verify_libc.execute", side_effect=lambda *_args, **_kwargs: print("startup retry")):
                execute_consumer(["consumer"], msan_startup_attempts=8)
        self.assertEqual(stdout.getvalue(), "")
        self.assertEqual(stderr.getvalue(), "startup retry\n")

    def test_msan_requires_real_main_executable_identity(self):
        args = SimpleNamespace(kind="glibc", binary=[Path("clean")], msan_fault=[Path("fault")], direct=False)
        with self.assertRaisesRegex(ValueError, "--direct"):
            verify(args)


if __name__ == "__main__":
    unittest.main()
