"""Exercise the actual guard with Clang's effective sanitizer/language flags.

Syntax-only probes need no SDK or runtime libraries and run on every host OS.
Native Darwin linking and execution require a macOS host and matching SDK;
these portable probes check the compiler diagnostic, not runtime behavior.
"""

import os
from pathlib import Path
import subprocess
import tempfile
import unittest


class DarwinSanitizerGuardTest(unittest.TestCase):
    def compile(self, *flags, target="arm64-apple-macos14", language="c++", cwd=None):
        guard = Path(os.environ["GUARD"]).resolve()
        # Match the toolchain's forced-include convention. Foreign build systems
        # can relocate the -isystem directory before changing to a crate/build
        # directory; the include name itself must not depend on the execroot.
        include = ["-isystem", str(guard.parent.parent),
                   "-include", "hermetic_llvm/" + guard.name]
        return subprocess.run(
            # LLVM's multicall binary dispatches on argv[0]; do not resolve
            # the clang symlink to the underlying executable named llvm.
            [os.path.abspath(os.environ["CLANG"]), "-target", target,
             "-x", language, "-fsyntax-only", *include, *flags, "-"],
            input="int main(void) { return 0; }\n", text=True, capture_output=True,
            cwd=cwd,
        )

    def assert_accepted(self, *flags, **kwargs):
        result = self.compile(*flags, **kwargs)
        self.assertEqual(result.returncode, 0, result.stderr)

    def assert_rejected(self, *flags, **kwargs):
        result = self.compile(*flags, **kwargs)
        self.assertNotEqual(result.returncode, 0)
        for message in [
            "UNSUPPORTED DARWIN SANITIZER CONFIGURATION", "ld64.lld",
            "catch handlers", "LLVM #224309", "darwin_linker=apple",
            "--features=no_exceptions", "--cxxopt=-fno-sanitize=function",
        ]:
            self.assertIn(message, result.stderr)

    def test_rejects_combination_even_without_throwing_source(self):
        self.assert_rejected("-fsanitize=address,undefined")

    def test_forced_include_survives_foreign_build_directory(self):
        with tempfile.TemporaryDirectory() as directory:
            self.assert_accepted(cwd=directory)
            self.assert_rejected("-fsanitize=address,undefined", cwd=directory)

    def test_rejects_separate_flags_and_function_only(self):
        self.assert_rejected("-fsanitize=undefined", "-fsanitize=address")
        self.assert_rejected("-fsanitize=address,function")

    def test_rejects_ubsan_without_asan(self):
        self.assert_rejected("-O0", "-fsanitize=undefined", "-fomit-frame-pointer")
        self.assert_rejected("-fsanitize=function")

    def test_accepts_without_function_sanitizer(self):
        for flags in [[], ["-fsanitize=address"], ["-fsanitize=undefined", "-fno-sanitize=function"]]:
            with self.subTest(flags=flags):
                self.assert_accepted(*flags)

    def test_accepts_exceptions_disabled(self):
        self.assert_accepted("-fsanitize=address,undefined", "-fno-exceptions")

    def test_accepts_only_function_check_disabled(self):
        self.assert_accepted("-fsanitize=address,undefined", "-fno-sanitize=function")

    def test_rejects_even_with_asan_disabled(self):
        self.assert_rejected("-fsanitize=address,undefined", "-fno-sanitize=address")

    def test_uses_final_compiler_flags(self):
        self.assert_rejected("-fno-exceptions", "-fexceptions", "-fsanitize=address,undefined")
        self.assert_rejected("-fsanitize=address,undefined", "-fno-sanitize=function", "-fsanitize=function")

    def test_c_bridge_with_exception_unwinding(self):
        flags = ["-O0", "-fsanitize=undefined", "-fomit-frame-pointer"]
        for language in ["c", "objective-c"]:
            with self.subTest(language=language):
                self.assert_rejected(*flags, "-fexceptions", language=language)
                disabled = ["-fno-exceptions"]
                if language == "objective-c":
                    # Darwin enables Objective-C exceptions independently.
                    disabled.append("-fno-objc-exceptions")
                self.assert_accepted(*flags, *disabled, language=language)
                self.assert_accepted(*flags, "-fexceptions", "-fno-sanitize=function", language=language)

    def test_protects_objective_cxx_too(self):
        self.assert_rejected("-fsanitize=address,undefined", language="objective-c++")

    def test_does_not_reject_other_targets(self):
        for target in ["x86_64-apple-macos14", "aarch64-unknown-linux-gnu"]:
            with self.subTest(target=target):
                self.assert_accepted("-fsanitize=address,undefined", target=target)


if __name__ == "__main__":
    unittest.main()
