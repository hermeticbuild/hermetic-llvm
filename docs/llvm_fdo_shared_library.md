<!-- Generated with Stardoc. Run bazel run //docs:update to regenerate. -->

# Experimental profiling rules

<a id="llvm_fdo_shared_library"></a>

## llvm_fdo_shared_library

<pre>
load("@llvm//rules/experimental:llvm_fdo_shared_library.bzl", "llvm_fdo_shared_library")

llvm_fdo_shared_library(*, <a href="#llvm_fdo_shared_library-name">name</a>, <a href="#llvm_fdo_shared_library-aspect_hints">aspect_hints</a>, <a href="#llvm_fdo_shared_library-compatible_with">compatible_with</a>, <a href="#llvm_fdo_shared_library-context_sensitive">context_sensitive</a>, <a href="#llvm_fdo_shared_library-cs_profile">cs_profile</a>,
                        <a href="#llvm_fdo_shared_library-deprecation">deprecation</a>, <a href="#llvm_fdo_shared_library-driver">driver</a>, <a href="#llvm_fdo_shared_library-exec_compatible_with">exec_compatible_with</a>, <a href="#llvm_fdo_shared_library-exec_group_compatible_with">exec_group_compatible_with</a>,
                        <a href="#llvm_fdo_shared_library-exec_properties">exec_properties</a>, <a href="#llvm_fdo_shared_library-features">features</a>, <a href="#llvm_fdo_shared_library-package_metadata">package_metadata</a>, <a href="#llvm_fdo_shared_library-profile">profile</a>, <a href="#llvm_fdo_shared_library-restricted_to">restricted_to</a>, <a href="#llvm_fdo_shared_library-tags">tags</a>,
                        <a href="#llvm_fdo_shared_library-target">target</a>, <a href="#llvm_fdo_shared_library-target_compatible_with">target_compatible_with</a>, <a href="#llvm_fdo_shared_library-testonly">testonly</a>, <a href="#llvm_fdo_shared_library-toolchains">toolchains</a>, <a href="#llvm_fdo_shared_library-visibility">visibility</a>, <a href="#llvm_fdo_shared_library-workloads">workloads</a>)
</pre>

Build an optimized variant of a shared library using LLVM profile data.

Build the consuming program with -c opt so the library and its callers
agree on the compilation mode.

With workloads, Bazel instruments both target and its executable driver in
opt mode, runs the driver once per workload, and rebuilds the library with
the collected counts. Set context_sensitive = True to repeat training after
inlining.

To reuse existing counts, supply profile and optionally cs_profile, omitting
driver and workloads. Use the resulting library in a consumer's dynamic_deps.
The fdo_profile and, when present, cs_fdo_profile output groups expose the
indexed files separately.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="llvm_fdo_shared_library-name"></a>name |  A unique name for this macro instance. Normally, this is also the name for the macro's main or only target. The names of any other targets that this macro might create will be this name with a string suffix.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="llvm_fdo_shared_library-aspect_hints"></a>aspect_hints |  <a href="https://bazel.build/reference/be/common-definitions#common.aspect_hints">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-compatible_with"></a>compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-context_sensitive"></a>context_sensitive |  Run the same workloads again after inlining. Requires Bazel 9+ and --@llvm//config:fdo_instrumentation=ir (the default).   | Boolean; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `False`  |
| <a id="llvm_fdo_shared_library-cs_profile"></a>cs_profile |  Indexed post-inlining counts to reuse alongside profile. Omit context_sensitive and workloads. Requires Bazel 9+.   | <a href="https://bazel.build/concepts/labels">Label</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-deprecation"></a>deprecation |  <a href="https://bazel.build/reference/be/common-definitions#common.deprecation">Inherited rule attribute</a>   | String; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-driver"></a>driver |  Required with workloads only. The executable must list the library in dynamic_deps and exercise it.   | <a href="https://bazel.build/concepts/labels">Label</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-exec_compatible_with"></a>exec_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-exec_group_compatible_with"></a>exec_group_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_group_compatible_with">Inherited rule attribute</a>   | Dictionary: String -> List of labels; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-exec_properties"></a>exec_properties |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_properties">Inherited rule attribute</a>   | <a href="https://bazel.build/rules/lib/core/dict">Dictionary: String -> String</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-features"></a>features |  <a href="https://bazel.build/reference/be/common-definitions#common.features">Inherited rule attribute</a>   | List of strings | optional |  `None`  |
| <a id="llvm_fdo_shared_library-package_metadata"></a>package_metadata |  <a href="https://bazel.build/reference/be/common-definitions#common.package_metadata">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-profile"></a>profile |  An indexed LLVM .profdata file or a target producing one, in place of workloads.   | <a href="https://bazel.build/concepts/labels">Label</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-restricted_to"></a>restricted_to |  <a href="https://bazel.build/reference/be/common-definitions#common.restricted_to">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-tags"></a>tags |  <a href="https://bazel.build/reference/be/common-definitions#common.tags">Inherited rule attribute</a>   | List of strings; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-target"></a>target |  The target to optimize. Configurable labels are selected in opt mode.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |
| <a id="llvm_fdo_shared_library-target_compatible_with"></a>target_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.target_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-testonly"></a>testonly |  <a href="https://bazel.build/reference/be/common-definitions#common.testonly">Inherited rule attribute</a>   | Boolean; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-toolchains"></a>toolchains |  <a href="https://bazel.build/reference/be/common-definitions#common.toolchains">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_fdo_shared_library-visibility"></a>visibility |  The visibility to be passed to this macro's exported targets. It always implicitly includes the location where this macro is instantiated, so this attribute only needs to be explicitly set if you want the macro's targets to be additionally visible somewhere else.   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  |
| <a id="llvm_fdo_shared_library-workloads"></a>workloads |  One or more workloads to run on the instrumented program when profile is omitted.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |


See the [profiling guide](../rules/experimental/README.md) for examples.
