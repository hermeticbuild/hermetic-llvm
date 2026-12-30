<!-- Generated with Stardoc. Run bazel run //docs:update to regenerate. -->

# Experimental profiling rules

<a id="llvm_order_file"></a>

## llvm_order_file

<pre>
load("@llvm//rules/experimental:llvm_order_file.bzl", "llvm_order_file")

llvm_order_file(<a href="#llvm_order_file-name">name</a>, <a href="#llvm_order_file-src">src</a>)
</pre>

Ask the linker to lay out functions in the order listed in a file.

Add this target directly to the deps of a binary or shared library on
Linux or macOS. A reusable library would propagate the order to every
link that consumes it.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="llvm_order_file-name"></a>name |  A unique name for this target.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="llvm_order_file-src"></a>src |  A linker order file or a target producing one, such as llvm_profdata_order.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |


See the [profiling guide](../rules/experimental/README.md) for examples.
