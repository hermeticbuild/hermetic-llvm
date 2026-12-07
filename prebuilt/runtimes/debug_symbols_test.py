"""A successful exit alone is not proof that a complete dSYM was generated."""

from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from debug_symbols import generate


class DebugSymbolsTest(unittest.TestCase):
    def test_missing_object_warning_is_fatal_even_with_exit_zero(self):
        result = subprocess.CompletedProcess([], 0, "", "warning: unable to open object file missing.o\n")
        with patch("debug_symbols.subprocess.run", return_value=result), \
             self.assertRaisesRegex(RuntimeError, "Cannot publish standalone runtime debug symbols"):
            generate("dsymutil", "runtime.dylib", "runtime.dSYM")

    def test_failed_tool_is_fatal(self):
        result = subprocess.CompletedProcess([], 1, "", "invalid Mach-O\n")
        with patch("debug_symbols.subprocess.run", return_value=result), \
             self.assertRaisesRegex(RuntimeError, "invalid Mach-O"):
            generate("dsymutil", "runtime.dylib", "runtime.dSYM")

    def test_empty_payload_is_fatal(self):
        with tempfile.TemporaryDirectory() as directory:
            result = subprocess.CompletedProcess([], 0, "", "")
            with patch("debug_symbols.subprocess.run", return_value=result), \
                 self.assertRaisesRegex(RuntimeError, "nonempty runtime dSYM"):
                generate("dsymutil", "runtime.dylib", directory)

    def test_preserves_nonempty_debug_payload(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "runtime.dSYM"
            dwarf = output / "Contents/Resources/DWARF/runtime.dylib"
            dwarf.parent.mkdir(parents=True)
            dwarf.write_bytes(b"debug information")
            result = subprocess.CompletedProcess([], 0, "", "")
            with patch("debug_symbols.subprocess.run", return_value=result) as tool:
                generate("dsymutil", "runtime.dylib", str(output))
            tool.assert_called_once_with(["dsymutil", "--num-threads", "1", "--verify", "runtime.dylib", "-o", str(output)],
                                         text=True, capture_output=True)
            self.assertEqual(b"debug information", dwarf.read_bytes())


if __name__ == "__main__":
    unittest.main()
