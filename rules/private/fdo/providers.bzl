"""Internal data passed from workloads to collection and indexing."""

visibility("private")

WorkloadInfo = provider(
    doc = "One execution of the instrumented binary or driver.",
    fields = {
        "args": "List of literal strings and File arguments.",
        "env": "Explicit environment variables.",
        "tools": "Executable data with their runfiles.",
        "inputs": "Depset of declared input files.",
        "key": "Stable, path-safe spelling of the workload label.",
    },
)

RawProfilesInfo = provider(
    doc = "Profile output of each training action.",
    fields = {
        "directories": "Workload key to raw directory, in workload label order.",
        "library": "ELF image to select before indexing, or None.",
    },
)
