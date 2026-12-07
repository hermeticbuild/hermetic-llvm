"""Validate Mach-O identities from bytes, not filenames or tool availability."""

from pathlib import Path
import json
import re
import struct
import subprocess
import tempfile
import unittest
from unittest import mock

import darwin_debug_test
from darwin_debug_test import apple_symbolize, macho_uuid, materialized_file
from integration_test import publication_command, run, verify_native_programs, verify_sanitizer_guard


def image(cpu=0x100000C, commands=None):
    commands = commands if commands is not None else [struct.pack("<2I", 0x1B, 24) + bytes(range(16))]
    payload = b"".join(commands)
    return struct.pack("<8I", 0xFEEDFACF, cpu, 0, 6, len(commands), len(payload), 0, 0) + payload


class DarwinDebugFixtureTest(unittest.TestCase):
    def test_preserved_producer_is_rejected_before_bazel_or_http_starts(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            marker = root / "producer-hidden/evidence"
            marker.parent.mkdir()
            marker.write_text("preserve me")
            with mock.patch("darwin_debug_test.subprocess.run") as build, \
                 mock.patch("darwin_debug_test.http.server.ThreadingHTTPServer") as server:
                with self.assertRaisesRegex(ValueError, "preserved producer evidence"):
                    darwin_debug_test.run(Path("/unused"), root, "23.1.6", "optimized", "aarch64")
            build.assert_not_called()
            server.assert_not_called()
            self.assertEqual("preserve me", marker.read_text())
            self.assertFalse((root / "producer").exists())


class MachOUuidTest(unittest.TestCase):
    def test_materialized_repository_survives_another_querys_execroot_cleanup(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            repository = root / "output/external/runtime_archive"
            repository.mkdir(parents=True)
            library = repository / "runtime.dylib"
            library.write_bytes(image())
            link = root / "execroot/external/runtime_archive"
            link.parent.mkdir(parents=True)
            link.symlink_to(repository, target_is_directory=True)
            selected = materialized_file(root / "execroot", "external/runtime_archive/runtime.dylib")
            link.unlink()
            self.assertEqual(library.resolve(), selected)
            self.assertEqual(image(), selected.read_bytes())

    def test_reads_uuid_and_cpu_from_load_commands(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "misleading-x86_64.dylib"
            path.write_bytes(image(commands=[struct.pack("<2I", 1, 8), struct.pack("<2I", 0x1B, 24) + bytes(range(16))]))
            self.assertEqual("00010203-0405-0607-0809-0a0b0c0d0e0f", macho_uuid(path, "aarch64"))
            with self.assertRaises(AssertionError):
                macho_uuid(path, "x86_64")
            path.write_bytes(image(cpu=0x1000007))
            self.assertEqual("00010203-0405-0607-0809-0a0b0c0d0e0f", macho_uuid(path, "x86_64"))

    def test_rejects_truncated_missing_and_ambiguous_identity(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "runtime.dylib"
            uuid_command = struct.pack("<2I", 0x1B, 24) + bytes(range(16))
            for data in [b"", b"ELF" + bytes(64), image()[:-1], image(commands=[]),
                         image(commands=[uuid_command, uuid_command]),
                         image(commands=[struct.pack("<2I", 0x1B, 8)]),
                         image(commands=[struct.pack("<2I", 1, 0)]),
                         image(commands=[struct.pack("<2I", 1, 0xFFFFFFFF)])]:
                with self.subTest(data=data):
                    path.write_bytes(data)
                    with self.assertRaises(AssertionError):
                        macho_uuid(path, "aarch64")


class AppleSymbolizerTest(unittest.TestCase):
    def test_native_command_checks_known_runtime_lines_for_either_cpu(self):
        for cpu, arch in [("aarch64", "arm64"), ("x86_64", "x86_64")]:
            with self.subTest(cpu=cpu), mock.patch("darwin_debug_test.subprocess.run") as execute:
                execute.return_value = subprocess.CompletedProcess([], 0, "probe (in runtime) (runtime.cc:3)\n", "")
                result = apple_symbolize(Path("/symbols with spaces/runtime"), cpu, "0x1000\n0x1004\n", {"runtime.cc:3"})
                self.assertIn("runtime.cc:3", result)
                self.assertEqual(["/usr/bin/atos", "-arch", arch, "-o", "/symbols with spaces/runtime", "0x1000", "0x1004"],
                                 execute.call_args.args[0])
                self.assertEqual(30, execute.call_args.kwargs["timeout"])
                self.assertEqual("", execute.call_args.kwargs["env"]["PATH"])

    def test_unrelated_source_line_cannot_count_as_success(self):
        with mock.patch("darwin_debug_test.subprocess.run") as execute:
            execute.return_value = subprocess.CompletedProcess([], 0, "probe (application.cc:3)\n", "")
            with self.assertRaisesRegex(AssertionError, "Apple runtime source-line lookup"):
                apple_symbolize(Path("/symbols/runtime"), "aarch64", "0x1000\n", {"runtime.cc:3"})

    def test_missing_dsym_must_lose_the_known_runtime_line(self):
        with mock.patch("darwin_debug_test.subprocess.run") as execute:
            execute.return_value = subprocess.CompletedProcess([], 0, "0x1000 (in runtime)\n", "")
            apple_symbolize(Path("/runtime"), "aarch64", "0x1000\n", {"runtime.cc:3"}, expect_lines=False)
            execute.return_value = subprocess.CompletedProcess([], 0, "probe (runtime.cc:3)\n", "")
            with self.assertRaisesRegex(AssertionError, "Apple runtime source-line lookup"):
                apple_symbolize(Path("/runtime"), "aarch64", "0x1000\n", {"runtime.cc:3"}, expect_lines=False)

    def test_tool_failure_is_not_a_missing_symbols_success(self):
        with mock.patch("darwin_debug_test.subprocess.run") as execute:
            execute.return_value = subprocess.CompletedProcess([], 1, "", "invalid object")
            with self.assertRaises(AssertionError):
                apple_symbolize(Path("/runtime"), "aarch64", "0x1000\n", {"runtime.cc:3"}, expect_lines=False)


class DarwinIntegrationOptionsTest(unittest.TestCase):
    def first_invocation(self, policy, cross=False, **limits):
        class BeforeBazel(RuntimeError):
            pass

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            checkout = root / "checkout"
            checkout.mkdir()
            (checkout / "llvm_versions.json").write_text('{"23.1.6": {}}')
            with mock.patch("integration_test.platform.machine", return_value="arm64"), \
                 mock.patch("integration_test.subprocess.run", side_effect=BeforeBazel) as execute, \
                 mock.patch("builtins.print"):
                with self.assertRaises(BeforeBazel):
                    run("23.1.6", checkout, root / "work", cross_target=cross, runtime_optimization=policy, **limits)
            call = execute.call_args
            return call.args[0], call.kwargs["cwd"].relative_to(root / "work")

    def test_optimized_policy_preserves_workspace_and_is_explicit(self):
        command, root = self.first_invocation("optimized")
        self.assertEqual(Path("23.1.6"), root)
        self.assertIn("--@llvm//config:runtimes_optimization_mode=optimized", command)
        self.assertIn("--batch", command)
        self.assertIn("--ignore_all_rc_files", command)
        self.assertIn("--host_jvm_args=-Xmx3g", command)
        self.assertIn("--jobs=2", command)

    def test_debug_policy_uses_an_independent_workspace(self):
        command, root = self.first_invocation("debug")
        self.assertEqual(Path("23.1.6-debug"), root)
        self.assertIn("--@llvm//config:runtimes_optimization_mode=debug", command)

    def test_cross_target_preserves_independent_cpus_with_debug_policy(self):
        command, _ = self.first_invocation("debug", cross=True)
        self.assertIn("--platforms=@llvm//platforms:macos_x86_64", command)
        self.assertIn("--extra_execution_platforms=@llvm//platforms:macos_aarch64", command)
        self.assertIn("--@llvm//config:runtimes_optimization_mode=debug", command)

    def test_publication_cli_retains_policy_and_resource_limits(self):
        command = publication_command(Path("/checkout"), Path("/workspace"), Path("/output"),
                                      "@llvm//:target", "@llvm//:execution", "debug")
        self.assertIn("--bazel-option=--@llvm//config:runtimes_optimization_mode=debug", command)
        self.assertIn("--bazel-startup-option=--ignore_all_rc_files", command)
        self.assertIn("--bazel-startup-option=--host_jvm_args=-Xmx3g", command)
        self.assertIn("--bazel-option=--jobs=2", command)
        self.assertIn("@llvm//:target", command)
        self.assertIn("@llvm//:execution", command)

    def test_small_limits_reach_builds_and_the_publication_subprocess(self):
        command, _ = self.first_invocation("optimized", jobs=1, jvm_heap="1g")
        self.assertIn("--host_jvm_args=-Xmx1g", command)
        self.assertIn("--jobs=1", command)
        publication = publication_command(Path("/checkout"), Path("/workspace"), Path("/output"),
                                          "@llvm//:target", "@llvm//:execution", "debug", jobs=1, jvm_heap="1g")
        for option in ["--bazel-startup-option=--batch", "--bazel-startup-option=--host_jvm_args=-Xmx1g",
                       "--bazel-option=--jobs=1"]:
            self.assertIn(option, publication)

    def test_invalid_limits_fail_before_creating_a_workspace(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory) / "not-created"
            with self.assertRaises(ValueError):
                run("23.1.6", Path("/no-checkout"), work, jvm_heap="0g")
            self.assertFalse(work.exists())

    def test_invalid_policy_fails_before_creating_a_workspace(self):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory) / "not-created"
            with self.assertRaisesRegex(ValueError, "Unknown runtime optimization"):
                run("23.1.6", Path("/not-a-checkout"), work, runtime_optimization="wrong")
            self.assertFalse(work.exists())


class DarwinNativeVerificationTest(unittest.TestCase):
    def exercise(self, directory, *, wrong_runtime=False, missing_trace=False, architecture="arm64", wrong_origin=False):
        root = Path(directory)
        output = root / "output"
        state = {}

        def bazel(command, *arguments):
            origin = "source" if "--@llvm//config:runtime_allow_download=false" in arguments else "prebuilt"
            variant = "asan" if "--@llvm//config:asan=true" in arguments else (
                "ubsan" if "--@llvm//config:ubsan=true" in arguments else "default")
            state.update(origin=origin, variant=variant)
            if command != "cquery":
                return ""
            if any(arg.startswith("@llvm//runtimes/compiler-rt:") for arg in arguments):
                name = "libclang_rt." + {"asan": "asan", "ubsan": "ubsan"}[variant] + "_osx_dynamic.dylib"
                repository = "runtime_archive_prebuilt" if origin == "prebuilt" or wrong_origin else "source"
                path = Path("bazel-out") / repository / "runtime files" / name
                library = output / "execroot/_main" / path
                library.parent.mkdir(parents=True, exist_ok=True)
                library.write_bytes((origin + variant).encode())
                state["library"] = library
                return str(path)
            target_set = next(arg for arg in arguments if arg.startswith("set("))
            return "\n".join("bazel-out/consumer/" + name for name in re.findall(r"//:(\w+)", target_set))

        def execute(command, **kwargs):
            name = Path(command[0]).name
            diagnostic = {"fault": "AddressSanitizer: heap-buffer-overflow",
                          "ubfault": "runtime error: signed integer overflow"}.get(name, "")
            trace = ""
            if state["variant"] != "default" and not missing_trace:
                library = state["library"]
                if wrong_runtime:
                    library = root / "wrong runtime" / library.name
                    library.parent.mkdir(exist_ok=True)
                    library.write_bytes(b"not the configured runtime")
                trace = "dyld[123]: <runtime-uuid> " + str(library) + "\n"
            self.assertEqual("1", kwargs["env"]["DYLD_PRINT_LIBRARIES"])
            self.assertEqual("", kwargs["env"]["DYLD_LIBRARY_PATH"])
            self.assertEqual("", kwargs["env"]["DYLD_FALLBACK_LIBRARY_PATH"])
            self.assertEqual(30, kwargs["timeout"])
            self.assertIn("abort_on_error=0", kwargs["env"]["ASAN_OPTIONS"])
            stdout = "exception caught" if name == "exceptions" else "runtime consumer"
            return subprocess.CompletedProcess(command, 86 if diagnostic else 0, stdout, trace + diagnostic)

        with mock.patch("integration_test.platform.machine", return_value="arm64"), \
             mock.patch("integration_test.subprocess.check_output", return_value=architecture), \
             mock.patch("integration_test.subprocess.run", side_effect=execute) as executions, \
             mock.patch("builtins.print"):
            verify_native_programs(bazel, root, output, "--strict", "debug")
        return json.loads((root / "native-results.json").read_text()), executions.call_count

    def test_covers_both_origins_and_all_three_primary_variants(self):
        with tempfile.TemporaryDirectory(prefix="darwin runtime test ") as directory:
            rows, calls = self.exercise(directory)
            self.assertEqual(6, len(rows))
            self.assertEqual(16, calls)
            self.assertEqual({(origin, variant) for origin in ["source", "prebuilt"]
                              for variant in ["default", "asan", "ubsan"]},
                             {(row["origin"], row["variant"]) for row in rows})
            for row in rows:
                self.assertEqual("debug", row["runtime_policy"])
                self.assertEqual("aarch64", row["target_cpu"])
                self.assertTrue(row["passed"])
                self.assertTrue(all(case["native_cpu_verified"] for case in row["executions"]))
                if row["variant"] != "default":
                    self.assertTrue(all(case["loaded_runtime_sha256"] for case in row["executions"]))

    def test_rejects_a_different_loaded_runtime(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(AssertionError, "loaded a different runtime"):
                self.exercise(directory, wrong_runtime=True)

    def test_rejects_a_missing_runtime_load_receipt(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(AssertionError, "runtime missing from dyld trace"):
                self.exercise(directory, missing_trace=True)

    def test_rejects_a_non_native_cpu_before_execution(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(AssertionError, "not the native CPU"):
                self.exercise(directory, architecture="x86_64")

    def test_rejects_prebuilt_selection_when_source_was_requested(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(AssertionError, "wrong runtime origin"):
                self.exercise(directory, wrong_origin=True)

    def guard_exercise(self, directory, architecture="arm64", *, wrong_runtime=False, missing_trace=False, wrong_origin=False):
        root = Path(directory)
        state = {}

        def bazel(command, *arguments, success=True):
            if not success:
                return "UNSUPPORTED DARWIN SANITIZER CONFIGURATION LLVM #224309 darwin_linker=apple --features=no_exceptions --cxxopt=-fno-sanitize=function"
            if command != "cquery":
                return ""
            if any(arg.startswith("@llvm//runtimes/compiler-rt:") for arg in arguments):
                origin = "source" if "--@llvm//config:runtime_allow_download=false" in arguments else "prebuilt"
                repository = "runtime_archive_prebuilt" if origin == "prebuilt" or wrong_origin else "source"
                family = "ubsan" if "@llvm//runtimes/compiler-rt:clang_rt.ubsan_standalone.shared" in arguments else "asan"
                name = "libclang_rt." + family + "_osx_dynamic.dylib"
                path = Path("bazel-out") / repository / "runtime files" / name
                library = root / "output/execroot/_main" / path
                library.parent.mkdir(parents=True, exist_ok=True)
                library.write_bytes((origin + family).encode())
                state[family] = library
                return str(path)
            targets = next(arg for arg in arguments if arg.startswith("set("))
            return "\n".join("bazel-out/consumer/" + name for name in re.findall(r"//:(\w+)", targets))

        def execute(command, **kwargs):
            name = Path(command[0]).name
            diagnostic = {"fault": "AddressSanitizer: heap-buffer-overflow",
                          "ubfault": "runtime error: signed integer overflow"}.get(name, "")
            stdout = "exception caught" if name == "exceptions" else "runtime consumer"
            traces = []
            for family, library in state.items():
                if family == "ubsan" and wrong_runtime:
                    library = root / "wrong runtime" / library.name
                    library.parent.mkdir(exist_ok=True)
                    library.write_bytes(b"not the configured runtime")
                if family != "ubsan" or not missing_trace:
                    traces.append("dyld[123]: <runtime-uuid> " + str(library) + "\n")
            trace = "".join(traces)
            self.assertEqual("1", kwargs["env"]["DYLD_PRINT_LIBRARIES"])
            self.assertEqual("", kwargs["env"]["DYLD_INSERT_LIBRARIES"])
            self.assertEqual("", kwargs["env"]["DYLD_LIBRARY_PATH"])
            self.assertEqual("", kwargs["env"]["DYLD_FALLBACK_LIBRARY_PATH"])
            self.assertEqual(30, kwargs["timeout"])
            return subprocess.CompletedProcess(command, 86 if diagnostic else 0, stdout, trace + diagnostic)

        with mock.patch("integration_test.platform.machine", return_value="arm64"), \
             mock.patch("integration_test.subprocess.check_output", return_value=architecture), \
             mock.patch("integration_test.subprocess.run", side_effect=execute) as calls, \
             mock.patch("builtins.print"):
            verify_sanitizer_guard(bazel, root, root / "output", "--strict", "debug")
        return json.loads((root / "sanitizer-guard-results.json").read_text()), calls.call_count

    def test_combined_workarounds_retain_policy_cpu_and_both_origins(self):
        with tempfile.TemporaryDirectory() as directory:
            rows, calls = self.guard_exercise(directory)
            self.assertEqual(8, len(rows))
            self.assertEqual(24, calls)
            self.assertEqual({"source", "prebuilt"}, {row["origin"] for row in rows})
            for row in rows:
                self.assertEqual("debug", row["runtime_policy"])
                self.assertEqual("aarch64", row["target_cpu"])
                self.assertTrue(all(case["native_cpu_verified"] for case in row["executions"]))
                self.assertTrue(all(len(case["loaded_runtimes"]) == 2 for case in row["executions"]))

    def test_combined_workarounds_reject_a_non_native_cpu(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(AssertionError, "not the native CPU"):
                self.guard_exercise(directory, architecture="x86_64")

    def test_combined_workarounds_reject_a_different_loaded_runtime(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(AssertionError, "loaded a different runtime"):
                self.guard_exercise(directory, wrong_runtime=True)

    def test_combined_workarounds_reject_a_missing_runtime_trace(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(AssertionError, "runtime missing from dyld trace"):
                self.guard_exercise(directory, missing_trace=True)

    def test_combined_workarounds_reject_a_prebuilt_when_source_was_requested(self):
        with tempfile.TemporaryDirectory() as directory:
            with self.assertRaisesRegex(AssertionError, "wrong runtime origin"):
                self.guard_exercise(directory, wrong_origin=True)


if __name__ == "__main__":
    unittest.main()
