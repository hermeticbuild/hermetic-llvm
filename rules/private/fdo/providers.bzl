"""Internal data passed from workloads to collection and indexing."""

visibility("private")

WorkloadInfo = provider(
    doc = "One execution of the instrumented binary or driver.",
    fields = {
        "args": "List of literal strings and File arguments.",
        "env": "Explicit environment variables.",
        "inputs": "Depset of declared input files.",
        "key": "Stable, path-safe spelling of the workload label.",
        "weight": "Positive integer multiplying the counts of this run.",
    },
)

RawProfilesInfo = provider(
    doc = "Profile output of each training action.",
    fields = {
        "directories": "Raw profile directories in workload label order.",
        "weights": "Weight of each directory, in the same order.",
    },
)
