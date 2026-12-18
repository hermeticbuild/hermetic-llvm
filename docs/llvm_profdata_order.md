<!-- Generated with Stardoc. Run bazel run //docs:update to regenerate. -->

# Experimental profiling rules

<a id="llvm_profdata_order"></a>

## llvm_profdata_order

<pre>
load("@llvm//rules/experimental:llvm_profdata_order.bzl", "llvm_profdata_order")

llvm_profdata_order(<a href="#llvm_profdata_order-name">name</a>, <a href="#llvm_profdata_order-profile">profile</a>)
</pre>

Derive a linker order file from the first calls recorded during training.

Supply a .profdata file with temporal traces, for example from
llvm_fdo_profile with instrumentation = "ir_temporal". Bazel runs
llvm-profdata order to produce one .order file and adds the standard
leading underscore to symbols for macOS targets.

Pass the result to llvm_order_file on the binary or shared library to order.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="llvm_profdata_order-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="llvm_profdata_order-profile"></a>profile |  One indexed LLVM .profdata file containing temporal traces.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |


See the [profiling guide](../rules/experimental/README.md) for examples.
