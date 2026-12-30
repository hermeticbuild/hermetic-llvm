<!-- Generated with Stardoc. Run bazel run //docs:update to regenerate. -->

# Experimental profiling rules

<a id="llvm_bolt_profile"></a>

## llvm_bolt_profile

<pre>
load("@llvm//rules/experimental:llvm_bolt_profile.bzl", "llvm_bolt_profile")

llvm_bolt_profile(*, <a href="#llvm_bolt_profile-name">name</a>, <a href="#llvm_bolt_profile-aspect_hints">aspect_hints</a>, <a href="#llvm_bolt_profile-compatible_with">compatible_with</a>, <a href="#llvm_bolt_profile-deprecation">deprecation</a>, <a href="#llvm_bolt_profile-exec_compatible_with">exec_compatible_with</a>,
                  <a href="#llvm_bolt_profile-exec_group_compatible_with">exec_group_compatible_with</a>, <a href="#llvm_bolt_profile-exec_properties">exec_properties</a>, <a href="#llvm_bolt_profile-features">features</a>, <a href="#llvm_bolt_profile-package_metadata">package_metadata</a>, <a href="#llvm_bolt_profile-program">program</a>,
                  <a href="#llvm_bolt_profile-restricted_to">restricted_to</a>, <a href="#llvm_bolt_profile-tags">tags</a>, <a href="#llvm_bolt_profile-target_compatible_with">target_compatible_with</a>, <a href="#llvm_bolt_profile-testonly">testonly</a>, <a href="#llvm_bolt_profile-toolchains">toolchains</a>, <a href="#llvm_bolt_profile-visibility">visibility</a>,
                  <a href="#llvm_bolt_profile-workloads">workloads</a>)
</pre>

Collect one BOLT .fdata profile for an existing Linux executable.

Bazel builds program in its current configuration, instruments a separate
copy for each workload and runs the copies on workers compatible with the
target platform. Multiple runs are merged with merge-fdata. The original
executable is unchanged.

Use a dynamically linked GNU/Linux x86-64 or AArch64 executable with symbols
and retained relocations. Set features = ["emit_relocs"] on the link target.
Pass this profile and the same executable to llvm_bolt_binary.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="llvm_bolt_profile-name"></a>name |  A unique name for this macro instance. Normally, this is also the name for the macro's main or only target. The names of any other targets that this macro might create will be this name with a string suffix.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="llvm_bolt_profile-aspect_hints"></a>aspect_hints |  <a href="https://bazel.build/reference/be/common-definitions#common.aspect_hints">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-compatible_with"></a>compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-deprecation"></a>deprecation |  <a href="https://bazel.build/reference/be/common-definitions#common.deprecation">Inherited rule attribute</a>   | String; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-exec_compatible_with"></a>exec_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-exec_group_compatible_with"></a>exec_group_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_group_compatible_with">Inherited rule attribute</a>   | Dictionary: String -> List of labels; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-exec_properties"></a>exec_properties |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_properties">Inherited rule attribute</a>   | <a href="https://bazel.build/rules/lib/core/dict">Dictionary: String -> String</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-features"></a>features |  <a href="https://bazel.build/reference/be/common-definitions#common.features">Inherited rule attribute</a>   | List of strings | optional |  `None`  |
| <a id="llvm_bolt_profile-package_metadata"></a>package_metadata |  <a href="https://bazel.build/reference/be/common-definitions#common.package_metadata">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-program"></a>program |  Linked executable to instrument, including any compiler FDO or ThinLTO optimizations.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |
| <a id="llvm_bolt_profile-restricted_to"></a>restricted_to |  <a href="https://bazel.build/reference/be/common-definitions#common.restricted_to">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-tags"></a>tags |  <a href="https://bazel.build/reference/be/common-definitions#common.tags">Inherited rule attribute</a>   | List of strings; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-target_compatible_with"></a>target_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.target_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-testonly"></a>testonly |  <a href="https://bazel.build/reference/be/common-definitions#common.testonly">Inherited rule attribute</a>   | Boolean; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-toolchains"></a>toolchains |  <a href="https://bazel.build/reference/be/common-definitions#common.toolchains">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_bolt_profile-visibility"></a>visibility |  The visibility to be passed to this macro's exported targets. It always implicitly includes the location where this macro is instantiated, so this attribute only needs to be explicitly set if you want the macro's targets to be additionally visible somewhere else.   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  |
| <a id="llvm_bolt_profile-workloads"></a>workloads |  One or more llvm_workload targets to run against instrumented copies of program.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | required |  |


See the [profiling guide](../rules/experimental/README.md) for examples.
