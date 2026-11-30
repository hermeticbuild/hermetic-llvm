"""The optional Docker startup workaround must not hide runtime failures."""

import argparse
import subprocess
import unittest
from unittest.mock import patch

from execute import add_bazel_resource_arguments, bazel_resource_options, execute


def result(code, stderr=""):
    return subprocess.CompletedProcess(["consumer"], code, "", stderr)


class BazelResourceTest(unittest.TestCase):
    def test_defaults_exit_after_each_invocation_and_bound_workers_and_heap(self):
        self.assertEqual((["--batch", "--ignore_all_rc_files", "--host_jvm_args=-Xmx3g"], ["--jobs=2"]),
                         bazel_resource_options())

    def test_explicit_small_limits_and_configured_workspace_rc_files(self):
        self.assertEqual((["--batch", "--host_jvm_args=-Xmx1024m"], ["--jobs=1"]),
                         bazel_resource_options(1, "1024m", ignore_rc=False))

    def test_invalid_limits_are_rejected(self):
        for jobs, heap in [(0, "1g"), (-1, "1g"), (True, "1g"), (1.5, "1g"),
                           (1, "0g"), (1, "-1g"), (1, "1"), (1, "1g --nobatch"), (1, None)]:
            with self.subTest(jobs=jobs, heap=heap), self.assertRaises(ValueError):
                bazel_resource_options(jobs, heap)

    def test_cli_has_consistent_defaults_and_explicit_limits(self):
        parser = argparse.ArgumentParser()
        add_bazel_resource_arguments(parser)
        defaults = parser.parse_args([])
        self.assertEqual((2, "3g"), (defaults.jobs, defaults.jvm_heap))
        small = parser.parse_args(["--jobs=1", "--jvm-heap=1g"])
        self.assertEqual((1, "1g"), (small.jobs, small.jvm_heap))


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
