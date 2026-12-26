<!-- Generated with Stardoc. Run bazel run //docs:update to regenerate. -->

# Experimental profiling rules

<a id="llvm_workload"></a>

## llvm_workload

<pre>
load("@llvm//rules/experimental:llvm_workload.bzl", "llvm_workload")

llvm_workload(<a href="#llvm_workload-name">name</a>, <a href="#llvm_workload-data">data</a>, <a href="#llvm_workload-args">args</a>, <a href="#llvm_workload-env">env</a>, <a href="#llvm_workload-weight">weight</a>)
</pre>

Describe one invocation of a program during profile training.

Pass this target in the workloads of llvm_fdo_profile, llvm_fdo_binary,
llvm_fdo_shared_library, llvm_bolt_profile or llvm_bolt_binary.
Each round runs the program with these arguments, input files and
environment variables. Reuse a workload across programs and rounds.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="llvm_workload-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="llvm_workload-data"></a>data |  Inputs available to the program.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |
| <a id="llvm_workload-args"></a>args |  One argument per item. Use $(execpath label) for a file in data.   | List of strings | optional |  `[]`  |
| <a id="llvm_workload-env"></a>env |  Environment variables for this run. Training reserves LLVM_PROFILE_FILE for the raw profiles.   | <a href="https://bazel.build/rules/lib/core/dict">Dictionary: String -> String</a> | optional |  `{}`  |
| <a id="llvm_workload-weight"></a>weight |  Positive integer multiplying this run's compiler profile counts, as if it ran that many times. llvm_bolt_profile accepts only 1.   | Integer | optional |  `1`  |


See the [profiling guide](../rules/experimental/README.md) for examples.
