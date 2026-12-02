#!/usr/bin/env python3
"""Materialize Mach-O debug maps while all declared link inputs still exist."""

from pathlib import Path
import subprocess
import sys


def generate(tool, library, output):
    # Publication must not quietly ship a partial dSYM. dsymutil may exit zero
    # after warning about missing producer objects, so reject its warnings too.
    result = subprocess.run([tool, "--num-threads", "1", "--verify", library, "-o", output],
                            text=True, capture_output=True)
    diagnostic = result.stdout + result.stderr
    if result.returncode or "warning:" in diagnostic.lower():
        raise RuntimeError(f"Cannot publish standalone runtime debug symbols for {library}:\n{diagnostic}")
    dwarf = Path(output) / "Contents/Resources/DWARF"
    if not dwarf.is_dir() or not any(path.is_file() and path.stat().st_size for path in dwarf.iterdir()):
        raise RuntimeError(f"dsymutil did not produce a nonempty runtime dSYM: {output}")


if __name__ == "__main__":
    generate(*sys.argv[1:])
