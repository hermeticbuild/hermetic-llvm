<!-- Generated with Stardoc. Run bazel run //docs:update to regenerate. -->

# Experimental profiling rules

<a id="llvm_bolt_binary"></a>

## llvm_bolt_binary

<pre>
load("@llvm//rules/experimental:llvm_bolt_binary.bzl", "llvm_bolt_binary")

llvm_bolt_binary(*, <a href="#llvm_bolt_binary-name">name</a>, <a href="#llvm_bolt_binary-args">args</a>, <a href="#llvm_bolt_binary-aspect_hints">aspect_hints</a>, <a href="#llvm_bolt_binary-compatible_with">compatible_with</a>, <a href="#llvm_bolt_binary-deprecation">deprecation</a>, <a href="#llvm_bolt_binary-exec_compatible_with">exec_compatible_with</a>,
                 <a href="#llvm_bolt_binary-exec_group_compatible_with">exec_group_compatible_with</a>, <a href="#llvm_bolt_binary-exec_properties">exec_properties</a>, <a href="#llvm_bolt_binary-features">features</a>, <a href="#llvm_bolt_binary-output_licenses">output_licenses</a>,
                 <a href="#llvm_bolt_binary-package_metadata">package_metadata</a>, <a href="#llvm_bolt_binary-profile">profile</a>, <a href="#llvm_bolt_binary-restricted_to">restricted_to</a>, <a href="#llvm_bolt_binary-tags">tags</a>, <a href="#llvm_bolt_binary-target">target</a>, <a href="#llvm_bolt_binary-target_compatible_with">target_compatible_with</a>,
                 <a href="#llvm_bolt_binary-testonly">testonly</a>, <a href="#llvm_bolt_binary-toolchains">toolchains</a>, <a href="#llvm_bolt_binary-visibility">visibility</a>, <a href="#llvm_bolt_binary-workloads">workloads</a>)
</pre>

Optimize a dynamically linked GNU/Linux x86-64 or AArch64 executable.

Supply either workloads to train instrumented copies of target or a profile
from an earlier run. Bazel runs BOLT on the original executable, preserving
its runfiles and run environment. The bolt_profile output group exposes
the .fdata used for the rewrite.

BOLT preserves the linked executable's library search paths. If they refer
to the original target's runfiles tree, bazel run can fail. Package the
libraries from this wrapper's runfiles at paths the executable can resolve.

A direct llvm_bolt_profile dependency must have trained the same executable.
For a supplied file you must ensure it matches the linked image. BOLT can
reject stale branch offsets but cannot verify the identity of the image.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="llvm_bolt_binary-name"></a>name |  A unique name for this macro instance. Normally, this is also the name for the macro's main or only target. The names of any other targets that this macro might create will be this name with a string suffix.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="llvm_bolt_binary-args"></a>args |  <a href="https://bazel.build/reference/be/common-definitions#binary.args">Inherited rule attribute</a>   | List of strings | optional |  `None`  |
| <a id="llvm_bolt_binary-aspect_hints"></a>aspect_hints |  <a href="https://bazel.build/reference/be/common-definitions#common.aspect_hints">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-compatible_with"></a>compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-deprecation"></a>deprecation |  <a href="https://bazel.build/reference/be/common-definitions#common.deprecation">Inherited rule attribute</a>   | String; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-exec_compatible_with"></a>exec_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-exec_group_compatible_with"></a>exec_group_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_group_compatible_with">Inherited rule attribute</a>   | Dictionary: String -> List of labels; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-exec_properties"></a>exec_properties |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_properties">Inherited rule attribute</a>   | <a href="https://bazel.build/rules/lib/core/dict">Dictionary: String -> String</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-features"></a>features |  <a href="https://bazel.build/reference/be/common-definitions#common.features">Inherited rule attribute</a>   | List of strings | optional |  `None`  |
| <a id="llvm_bolt_binary-output_licenses"></a>output_licenses |  <a href="https://bazel.build/reference/be/common-definitions#binary.output_licenses">Inherited rule attribute</a>   | List of strings | optional |  `None`  |
| <a id="llvm_bolt_binary-package_metadata"></a>package_metadata |  <a href="https://bazel.build/reference/be/common-definitions#common.package_metadata">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-profile"></a>profile |  An llvm_bolt_profile target or a matching .fdata file. Skips workload training.   | <a href="https://bazel.build/concepts/labels">Label</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-restricted_to"></a>restricted_to |  <a href="https://bazel.build/reference/be/common-definitions#common.restricted_to">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-tags"></a>tags |  <a href="https://bazel.build/reference/be/common-definitions#common.tags">Inherited rule attribute</a>   | List of strings; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-target"></a>target |  Linked executable to rewrite. Enable emit_relocs on the target that owns the link.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |
| <a id="llvm_bolt_binary-target_compatible_with"></a>target_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.target_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-testonly"></a>testonly |  <a href="https://bazel.build/reference/be/common-definitions#common.testonly">Inherited rule attribute</a>   | Boolean; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-toolchains"></a>toolchains |  <a href="https://bazel.build/reference/be/common-definitions#common.toolchains">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_bolt_binary-visibility"></a>visibility |  The visibility to be passed to this macro's exported targets. It always implicitly includes the location where this macro is instantiated, so this attribute only needs to be explicitly set if you want the macro's targets to be additionally visible somewhere else.   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  |
| <a id="llvm_bolt_binary-workloads"></a>workloads |  One or more llvm_workload targets for BOLT training when profile is omitted.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |


See the [profiling guide](../rules/experimental/README.md) for examples.
