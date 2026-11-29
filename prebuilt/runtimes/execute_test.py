"""The optional Docker startup workaround must not hide runtime failures."""

import subprocess
import unittest
from unittest.mock import patch

from execute import execute


def result(code, stderr=""):
    return subprocess.CompletedProcess(["consumer"], code, "", stderr)


class ExecuteTest(unittest.TestCase):
    @patch("execute.subprocess.run")
    def test_default_is_strict(self, run):
        run.return_value = result(1, "FATAL: MemorySanitizer: unable to disable ASLR")
        self.assertEqual(1, execute(["consumer"], env={}).returncode)
        self.assertEqual(1, run.call_count)

    @patch("execute.subprocess.run")
    def test_only_exact_startup_failure_can_retry(self, run):
        run.side_effect = [result(1, "FATAL: MemorySanitizer: unable to disable ASLR"), result(0)]
        self.assertEqual(0, execute(["consumer"], env={}, msan_startup_attempts=3).returncode)
        self.assertEqual(2, run.call_count)

    @patch("execute.subprocess.run")
    def test_findings_and_program_failures_never_retry(self, run):
        for diagnostic in ["MemorySanitizer: use-of-uninitialized-value", "AddressSanitizer: heap-buffer-overflow", "terminate called", "segmentation fault",
                           "FATAL: MemorySanitizer: unable to disable ASLR\nMemorySanitizer: use-of-uninitialized-value"]:
            run.reset_mock()
            run.return_value = result(1, diagnostic)
            self.assertEqual(1, execute(["consumer"], env={}, msan_startup_attempts=8).returncode)
            self.assertEqual(1, run.call_count)

    @patch("execute.subprocess.run")
    def test_exhaustion_still_fails(self, run):
        run.return_value = result(1, "FATAL: MemorySanitizer: unable to disable ASLR")
        self.assertEqual(1, execute(["consumer"], env={}, msan_startup_attempts=2).returncode)
        self.assertEqual(2, run.call_count)


if __name__ == "__main__":
    unittest.main()
