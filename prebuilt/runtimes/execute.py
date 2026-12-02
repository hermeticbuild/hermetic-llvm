"""Bounded verification commands and opt-in retries for MSan startup failures."""

import re
import subprocess


def bazel_resource_options(jobs=2, jvm_heap="3g", *, ignore_rc=True):
    """Exit after each invocation; bound workers and the JVM, not total RSS."""
    if isinstance(jobs, bool) or not isinstance(jobs, int) or jobs < 1:
        raise ValueError("Bazel jobs must be a positive integer")
    if not isinstance(jvm_heap, str) or not re.fullmatch(r"[1-9][0-9]*[mMgG]", jvm_heap):
        raise ValueError("Bazel JVM heap must be a positive size in m or g, such as 1024m or 1g")
    return (["--batch", *(["--ignore_all_rc_files"] if ignore_rc else []), f"--host_jvm_args=-Xmx{jvm_heap}"],
            [f"--jobs={jobs}"])


def add_bazel_resource_arguments(parser):
    parser.add_argument("--jobs", type=int, default=2, help="Maximum concurrent Bazel jobs (default: 2)")
    parser.add_argument("--jvm-heap", default="3g", help="Bazel JVM maximum heap, not total process memory (default: 3g)")


def execute(command, *, env, msan_startup_attempts=1):
    """Never retry sanitizer findings or application failures.

    Docker may block personality(ADDR_NO_RANDOMIZE). MSan then cannot repair
    an incompatible randomized address layout. A fresh process can receive a
    supported layout without changing ASLR/security settings. This workaround
    is explicit and bounded; native CI keeps one attempt by default.
    """
    if msan_startup_attempts < 1:
        raise ValueError("MSan startup attempts must be positive")
    for attempt in range(msan_startup_attempts):
        result = subprocess.run(command, text=True, capture_output=True, env=env)
        lines = [line for line in result.stderr.splitlines() if line.strip()]
        startup_failure = (
            result.returncode != 0 and not result.stdout and lines
            and any(line.startswith("FATAL: MemorySanitizer: unable to disable ASLR") for line in lines)
            and all(line.startswith(("FATAL: MemorySanitizer: unable to disable ASLR",
                                     "FATAL: Please rerun without sandboxing and/or ASLR.")) for line in lines)
        )
        if not startup_failure or attempt + 1 == msan_startup_attempts:
            return result
        print(f"MSan startup address-layout retry {attempt + 1}: {command[0]}", flush=True)
    raise AssertionError("unreachable")
