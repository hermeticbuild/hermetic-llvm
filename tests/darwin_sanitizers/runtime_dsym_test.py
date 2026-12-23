"""Check a Darwin runtime debug map and symbolize using only its dSYM."""

import os
from pathlib import Path
import subprocess
import unittest


class RuntimeDsymTest(unittest.TestCase):
    def test_runtime_debug_info(self):
        dylib = Path(os.environ["DYLIB"])
        bundle = Path(os.environ["DSYM"])
        symbols = subprocess.check_output([os.environ["NM"], "-ap", dylib], text=True)
        objects = [line for line in symbols.splitlines() if " OSO " in line]
        self.assertTrue(objects)
        for line in objects:
            self.assertNotIn("bazel-out/", line)
        for path in bundle.rglob("*.yml"):
            self.assertNotIn("bazel-out/", path.read_text())

        address = next(line.split()[0] for line in symbols.splitlines()
                       if line.endswith(" ___ubsan_handle_add_overflow"))
        dwarf = bundle / "Contents" / "Resources" / "DWARF" / dylib.name
        result = subprocess.check_output(
            [os.environ["SYMBOLIZER"], "--obj=" + str(dwarf), "0x" + address],
            text=True,
        )
        self.assertRegex(result, r"ubsan_handlers\.cpp:[1-9][0-9]*:")


if __name__ == "__main__":
    unittest.main()
