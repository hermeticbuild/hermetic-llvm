<!-- Generated with Stardoc. Run bazel run //docs:update to regenerate. -->

# Experimental profiling rules

<a id="llvm_fdo_profile"></a>

## llvm_fdo_profile

<pre>
load("@llvm//rules/experimental:llvm_fdo_profile.bzl", "llvm_fdo_profile")

llvm_fdo_profile(*, <a href="#llvm_fdo_profile-name">name</a>, <a href="#llvm_fdo_profile-aspect_hints">aspect_hints</a>, <a href="#llvm_fdo_profile-base_profile">base_profile</a>, <a href="#llvm_fdo_profile-compatible_with">compatible_with</a>, <a href="#llvm_fdo_profile-deprecation">deprecation</a>,
                 <a href="#llvm_fdo_profile-exec_compatible_with">exec_compatible_with</a>, <a href="#llvm_fdo_profile-exec_group_compatible_with">exec_group_compatible_with</a>, <a href="#llvm_fdo_profile-exec_properties">exec_properties</a>, <a href="#llvm_fdo_profile-features">features</a>,
                 <a href="#llvm_fdo_profile-instrumentation">instrumentation</a>, <a href="#llvm_fdo_profile-library">library</a>, <a href="#llvm_fdo_profile-package_metadata">package_metadata</a>, <a href="#llvm_fdo_profile-program">program</a>, <a href="#llvm_fdo_profile-restricted_to">restricted_to</a>, <a href="#llvm_fdo_profile-tags">tags</a>,
                 <a href="#llvm_fdo_profile-target_compatible_with">target_compatible_with</a>, <a href="#llvm_fdo_profile-testonly">testonly</a>, <a href="#llvm_fdo_profile-toolchains">toolchains</a>, <a href="#llvm_fdo_profile-visibility">visibility</a>, <a href="#llvm_fdo_profile-workloads">workloads</a>)
</pre>

Build an indexed LLVM .profdata file by running a program on workloads.

Bazel builds program in opt mode with instrumentation enabled, runs it once
per workload on a worker compatible with the target platform, and merges
the recorded counts. Building this target stops after producing the profile.

Pass the result to llvm_fdo_binary or llvm_fdo_shared_library as profile.
With instrumentation = "ir_temporal", the same file also contains the
first-call traces that llvm_profdata_order uses to order functions.

For context-sensitive training, supply an indexed IR profile as base_profile.
The compiler uses its counts to guide inlining, then instruments the inlined
code. This round produces the second file to pass as cs_profile alongside
the original base profile.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="llvm_fdo_profile-name"></a>name |  A unique name for this macro instance. Normally, this is also the name for the macro's main or only target. The names of any other targets that this macro might create will be this name with a string suffix.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="llvm_fdo_profile-aspect_hints"></a>aspect_hints |  <a href="https://bazel.build/reference/be/common-definitions#common.aspect_hints">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-base_profile"></a>base_profile |  Use an indexed IR profile to guide inlining and collect context-sensitive counts in this round.   | <a href="https://bazel.build/concepts/labels">Label</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-compatible_with"></a>compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-deprecation"></a>deprecation |  <a href="https://bazel.build/reference/be/common-definitions#common.deprecation">Inherited rule attribute</a>   | String; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-exec_compatible_with"></a>exec_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-exec_group_compatible_with"></a>exec_group_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_group_compatible_with">Inherited rule attribute</a>   | Dictionary: String -> List of labels; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-exec_properties"></a>exec_properties |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_properties">Inherited rule attribute</a>   | <a href="https://bazel.build/rules/lib/core/dict">Dictionary: String -> String</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-features"></a>features |  <a href="https://bazel.build/reference/be/common-definitions#common.features">Inherited rule attribute</a>   | List of strings | optional |  `None`  |
| <a id="llvm_fdo_profile-instrumentation"></a>instrumentation |  Choose ir, ir_temporal or frontend for this round, or inherit --@llvm//config:fdo_instrumentation. With base_profile, omit this attribute or use ir.   | String; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `""`  |
| <a id="llvm_fdo_profile-library"></a>library |  Shared library exercised by the program. It must appear in the program's direct dynamic_deps.   | <a href="https://bazel.build/concepts/labels">Label</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-package_metadata"></a>package_metadata |  <a href="https://bazel.build/reference/be/common-definitions#common.package_metadata">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-program"></a>program |  Executable to build and run. For a shared library, supply the driver that exercises it.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |
| <a id="llvm_fdo_profile-restricted_to"></a>restricted_to |  <a href="https://bazel.build/reference/be/common-definitions#common.restricted_to">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-tags"></a>tags |  <a href="https://bazel.build/reference/be/common-definitions#common.tags">Inherited rule attribute</a>   | List of strings; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-target_compatible_with"></a>target_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.target_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-testonly"></a>testonly |  <a href="https://bazel.build/reference/be/common-definitions#common.testonly">Inherited rule attribute</a>   | Boolean; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-toolchains"></a>toolchains |  <a href="https://bazel.build/reference/be/common-definitions#common.toolchains">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_fdo_profile-visibility"></a>visibility |  The visibility to be passed to this macro's exported targets. It always implicitly includes the location where this macro is instantiated, so this attribute only needs to be explicitly set if you want the macro's targets to be additionally visible somewhere else.   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  |
| <a id="llvm_fdo_profile-workloads"></a>workloads |  One or more llvm_workload targets.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | required |  |


See the [profiling guide](../rules/experimental/README.md) for examples.
