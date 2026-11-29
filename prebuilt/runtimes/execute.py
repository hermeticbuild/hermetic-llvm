"""Strict consumer execution, with opt-in retries for MSan's Docker startup issue."""

import subprocess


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
