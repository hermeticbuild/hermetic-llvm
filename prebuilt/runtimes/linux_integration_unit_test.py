"""Archive-notice and ELF checks used by real runtime integration runs."""

import io
import hashlib
import json
from pathlib import Path
import tarfile
import tempfile
import unittest
from unittest import mock

import linux_integration_test
import mode_sharing_test
import musl_integration_test
from linux_integration_test import verify_elf_cpu
from musl_integration_test import _retain_binary
from produce import verify_runtime_notices


class BazelLifecycleTest(unittest.TestCase):
    def first_invocation(self, module, **limits):
        class BeforeBazel(RuntimeError):
            pass

        servers = []
        threads = []
        server_type = module.http.server.ThreadingHTTPServer
        thread_type = module.threading.Thread

        def server(*args, **kwargs):
            value = server_type(*args, **kwargs)
            servers.append(value)
            return value

        def thread(*args, **kwargs):
            value = thread_type(*args, **kwargs)
            threads.append(value)
            return value

        with tempfile.TemporaryDirectory() as directory:
            checkout = Path(directory) / "checkout"
            gcc = checkout / "3rd_party/gcc"
            gcc.mkdir(parents=True)
            (gcc / "version.bzl").write_text('DEFAULT_GCC_VERSION = "15.2.0"')
            (checkout / "llvm_versions.json").write_text('{"23.1.6": {}}')
            args = [checkout, Path(directory) / "work", "23.1.6", ["libcxx"], ["default"]]
            if module is linux_integration_test:
                args.extend([["opt"], ["optimized"]])
            with mock.patch.object(module.platform, "machine", return_value="x86_64"), \
                 mock.patch.object(module.http.server, "ThreadingHTTPServer", side_effect=server), \
                 mock.patch.object(module.threading, "Thread", side_effect=thread), \
                 mock.patch.object(module.subprocess, "run", side_effect=BeforeBazel) as execute, \
                 mock.patch("builtins.print"):
                with self.assertRaises(BeforeBazel):
                    module.run(*args, **limits)
            self.assertEqual(1, len(servers))
            self.assertEqual(-1, servers[0].fileno(), "HTTP socket must close even after a build error")
            self.assertEqual(1, len(threads))
            self.assertFalse(threads[0].is_alive(), "HTTP worker must exit before returning")
            return execute.call_args.args[0]

    def test_glibc_and_musl_have_bounded_defaults_and_no_idle_jvm(self):
        for module in [linux_integration_test, musl_integration_test]:
            with self.subTest(module=module.__name__):
                command = self.first_invocation(module)
                for option in ["--batch", "--ignore_all_rc_files", "--host_jvm_args=-Xmx3g", "--jobs=2"]:
                    self.assertIn(option, command)
                self.assertLess(command.index("--batch"), command.index("--jobs=2"))

    def test_glibc_and_musl_honor_small_explicit_limits(self):
        for module in [linux_integration_test, musl_integration_test]:
            with self.subTest(module=module.__name__):
                command = self.first_invocation(module, jobs=1, jvm_heap="1g")
                self.assertIn("--host_jvm_args=-Xmx1g", command)
                self.assertIn("--jobs=1", command)
                self.assertNotIn("--jobs=2", command)

    def test_invalid_limits_fail_before_reading_or_creating_workspaces(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory) / "not-created"
            for module in [linux_integration_test, musl_integration_test]:
                args = [Path("/no-checkout"), work, "23.1.6", ["libcxx"], ["default"]]
                if module is linux_integration_test:
                    args.extend([["opt"], ["optimized"]])
                with self.subTest(module=module.__name__), self.assertRaises(ValueError):
                    module.run(*args, jobs=0)
                self.assertFalse(work.exists())

    def test_mode_sharing_exits_without_disabling_the_callers_rc(self):
        with tempfile.TemporaryDirectory() as directory:
            with mock.patch("mode_sharing_test.subprocess.run", side_effect=RuntimeError("before Bazel")) as execute:
                with self.assertRaisesRegex(RuntimeError, "before Bazel"):
                    mode_sharing_test.verify(Path(directory), Path(directory), [], [], jobs=1, jvm_heap="1g")
            command = execute.call_args.args[0]
            for option in ["--batch", "--host_jvm_args=-Xmx1g", "--jobs=1"]:
                self.assertIn(option, command)
            self.assertNotIn("--ignore_all_rc_files", command)


class ElfArchitectureTest(unittest.TestCase):
    def test_cpu_must_match_the_actual_elf_not_its_filename(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / "program"
            for cpu, machine, other in [("aarch64", 183, "x86_64"), ("x86_64", 62, "aarch64")]:
                with self.subTest(cpu=cpu):
                    binary.write_bytes(b"\x7fELF\x02\x01" + bytes(12) + machine.to_bytes(2, "little"))
                    verify_elf_cpu(binary, cpu)
                    with self.assertRaises(AssertionError):
                        verify_elf_cpu(binary, other)

    def test_rejects_truncated_non_elf_32_bit_and_big_endian_files(self):
        valid = b"\x7fELF\x02\x01" + bytes(12) + (62).to_bytes(2, "little")
        invalid = [b"", valid[:19], b"not an ELF program" + bytes(20),
                   valid[:4] + b"\x01" + valid[5:], valid[:5] + b"\x02" + valid[6:]]
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / "program"
            for header in invalid:
                with self.subTest(header=header):
                    binary.write_bytes(header)
                    with self.assertRaises(AssertionError):
                        verify_elf_cpu(binary, "x86_64")


class RetainedBinaryTest(unittest.TestCase):
    def test_repeated_read_only_library_is_not_rewritten(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            binary = root / "libc++.so.1"
            binary.write_bytes(b"\x7fELF\x02\x01" + bytes(12) + (183).to_bytes(2, "little") + b"library")
            binary.chmod(0o444)
            destination = root / "verified" / binary.name
            first = _retain_binary(binary, destination, root, "aarch64")
            with mock.patch("produce.shutil.copy2", side_effect=AssertionError("must not rewrite")):
                self.assertEqual(first, _retain_binary(binary, destination, root, "aarch64"))
            self.assertEqual(0o444, destination.stat().st_mode & 0o777)

    def test_retained_bytes_are_immutable(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            binary = root / "clean"
            header = b"\x7fELF\x02\x01" + bytes(12) + (183).to_bytes(2, "little")
            binary.write_bytes(header + b"first")
            destination = root / "verified" / "clean"
            _retain_binary(binary, destination, root, "aarch64")
            binary.write_bytes(header + b"changed")
            with self.assertRaisesRegex(ValueError, "Refusing to replace retained verification bytes"):
                _retain_binary(binary, destination, root, "aarch64")
            self.assertEqual(header + b"first", destination.read_bytes())

    def test_receipt_survives_a_later_configuration_replacing_the_binary(self):
        for cpu, machine in [("x86_64", 62), ("aarch64", 183)]:
            with self.subTest(cpu=cpu), tempfile.TemporaryDirectory() as directory:
                root = Path(directory)
                binary = root / "clean"
                original = b"\x7fELF\x02\x01" + bytes(12) + machine.to_bytes(2, "little") + b"original bytes"
                binary.write_bytes(original)
                binary.chmod(0o755)
                destination = root / "verified" / "clean"
                receipt = _retain_binary(binary, destination, root, cpu)
                binary.write_bytes(b"replaced by another configuration")
                self.assertEqual(original, destination.read_bytes())
                self.assertEqual(cpu, receipt["target_cpu"])
                self.assertEqual("verified/clean", receipt["binary_file"])
                self.assertEqual(hashlib.sha256(original).hexdigest(), receipt["binary_sha256"])
                self.assertTrue(destination.stat().st_mode & 0o111)

    def test_receipt_rejects_a_wrong_cpu(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            binary = root / "clean"
            binary.write_bytes(b"\x7fELF\x02\x01" + bytes(12) + (183).to_bytes(2, "little"))
            with self.assertRaises(AssertionError):
                _retain_binary(binary, root / "verified" / "clean", root, "x86_64")


class RuntimeNoticeTest(unittest.TestCase):
    LLVM_NOTICES = ["licenses/" + name + ".LICENSE.TXT"
                    for name in ["llvm", "compiler-rt", "libcxx", "libcxxabi", "libunwind"]]
    GCC_NOTICES = ["licenses/" + name for name in
                   ["COPYING", "COPYING.LIB", "COPYING.RUNTIME", "COPYING3", "COPYING3.LIB"]]

    def archive(self, root, notices, *, artifacts=None, triple="x86_64-unknown-linux-gnu",
                embedded_notices=None, empty=None, extra=None):
        entry = {"notices": notices, "artifacts": artifacts or {}, "target_triple": triple}
        path = Path(root) / "runtime.tar.gz"
        with tarfile.open(path, "w:gz") as archive:
            members = {name: b"Runtime redistribution notice\n" for name in notices}
            members.update(extra or {})
            if empty:
                members[empty] = b""
            manifest = dict(entry, notices=notices if embedded_notices is None else embedded_notices)
            members["runtime.json"] = json.dumps(manifest).encode()
            for name, content in members.items():
                member = tarfile.TarInfo(name)
                member.size = len(content)
                archive.addfile(member, io.BytesIO(content))
        return path, entry

    def test_llvm_gnu_and_musl_notice_requirements(self):
        for gnu in [False, True]:
            for musl in [False, True]:
                with self.subTest(gnu=gnu, musl=musl), tempfile.TemporaryDirectory() as root:
                    notices = self.LLVM_NOTICES + (self.GCC_NOTICES if gnu else [])
                    if musl:
                        notices += ["licenses/COPYRIGHT"]
                    path, entry = self.archive(root, notices,
                                               artifacts={"libstdcxx/libstdcxx.static": {}} if gnu else {},
                                               triple="x86_64-unknown-linux-" + ("musl" if musl else "gnu"))
                    verify_runtime_notices(path, entry)

    def test_requires_gcc_and_musl_texts_for_the_selected_distribution(self):
        cases = [dict(artifacts={"libstdcxx/libstdcxx.static": {}}),
                 dict(triple="aarch64-unknown-linux-musl")]
        for options in cases:
            with self.subTest(options=options), tempfile.TemporaryDirectory() as root:
                path, entry = self.archive(root, self.LLVM_NOTICES, **options)
                with self.assertRaisesRegex(AssertionError, "missing required notices"):
                    verify_runtime_notices(path, entry)

    def test_rejects_missing_duplicate_empty_and_unlisted_notices(self):
        cases = [
            (self.LLVM_NOTICES[1:], {}, "missing required notices"),
            (self.LLVM_NOTICES + [self.LLVM_NOTICES[0]], {}, "duplicate notice paths"),
            (self.LLVM_NOTICES, {"empty": self.LLVM_NOTICES[0]}, "empty/non-file notice"),
            (self.LLVM_NOTICES, {"extra": {"licenses/unlisted": b"notice"}}, "unlisted"),
            (self.LLVM_NOTICES, {"embedded_notices": []}, "manifest/catalog notice mismatch"),
        ]
        for notices, options, message in cases:
            with self.subTest(message=message), tempfile.TemporaryDirectory() as root:
                path, entry = self.archive(root, notices, **options)
                with self.assertRaisesRegex(AssertionError, message):
                    verify_runtime_notices(path, entry)


if __name__ == "__main__":
    unittest.main()
