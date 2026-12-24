<!-- Generated with Stardoc. Run bazel run //docs:update to regenerate. -->

# Experimental profiling rules

<a id="llvm_fdo_binary"></a>

## llvm_fdo_binary

<pre>
load("@llvm//rules/experimental:llvm_fdo_binary.bzl", "llvm_fdo_binary")

llvm_fdo_binary(*, <a href="#llvm_fdo_binary-name">name</a>, <a href="#llvm_fdo_binary-args">args</a>, <a href="#llvm_fdo_binary-aspect_hints">aspect_hints</a>, <a href="#llvm_fdo_binary-compatible_with">compatible_with</a>, <a href="#llvm_fdo_binary-context_sensitive">context_sensitive</a>, <a href="#llvm_fdo_binary-cs_profile">cs_profile</a>,
                <a href="#llvm_fdo_binary-deprecation">deprecation</a>, <a href="#llvm_fdo_binary-exec_compatible_with">exec_compatible_with</a>, <a href="#llvm_fdo_binary-exec_group_compatible_with">exec_group_compatible_with</a>, <a href="#llvm_fdo_binary-exec_properties">exec_properties</a>,
                <a href="#llvm_fdo_binary-features">features</a>, <a href="#llvm_fdo_binary-output_licenses">output_licenses</a>, <a href="#llvm_fdo_binary-package_metadata">package_metadata</a>, <a href="#llvm_fdo_binary-profile">profile</a>, <a href="#llvm_fdo_binary-restricted_to">restricted_to</a>, <a href="#llvm_fdo_binary-tags">tags</a>, <a href="#llvm_fdo_binary-target">target</a>,
                <a href="#llvm_fdo_binary-target_compatible_with">target_compatible_with</a>, <a href="#llvm_fdo_binary-testonly">testonly</a>, <a href="#llvm_fdo_binary-toolchains">toolchains</a>, <a href="#llvm_fdo_binary-visibility">visibility</a>, <a href="#llvm_fdo_binary-workloads">workloads</a>)
</pre>

Build an optimized variant of an executable using LLVM profile data.

With workloads, Bazel builds an instrumented copy of target in opt mode,
runs it once per workload, and rebuilds it with the collected counts.
Set context_sensitive = True to repeat training after inlining.

To reuse existing counts, supply profile instead of workloads and optionally
cs_profile for the post-inlining counts. The resulting executable preserves
the original runfiles and run environment. The fdo_profile and, when present,
cs_fdo_profile output groups expose the indexed files separately.

On Windows, files such as DLLs next to the target's executable are staged
next to the optimized executable, together with the sibling lib directory
of an executable in a bin directory. A genrule that runs it through $(execpath)
does not see its runfiles, so list a filegroup selecting the
additional_runfiles output group in tools as well.

On Linux, bazel run can fail if the linked executable searches for shared
libraries in the original target's runfiles tree. Package the libraries
from this wrapper's runfiles at paths the executable can resolve.

**ATTRIBUTES**


| Name  | Description | Type | Mandatory | Default |
| :------------- | :------------- | :------------- | :------------- | :------------- |
| <a id="llvm_fdo_binary-name"></a>name |  A unique name for this macro instance. Normally, this is also the name for the macro's main or only target. The names of any other targets that this macro might create will be this name with a string suffix.   | <a href="https://bazel.build/concepts/labels#target-names">Name</a> | required |  |
| <a id="llvm_fdo_binary-args"></a>args |  <a href="https://bazel.build/reference/be/common-definitions#binary.args">Inherited rule attribute</a>   | List of strings | optional |  `None`  |
| <a id="llvm_fdo_binary-aspect_hints"></a>aspect_hints |  <a href="https://bazel.build/reference/be/common-definitions#common.aspect_hints">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-compatible_with"></a>compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-context_sensitive"></a>context_sensitive |  Run the same workloads again after inlining. Requires Bazel 9+ and --@llvm//config:fdo_instrumentation=ir (the default).   | Boolean; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `False`  |
| <a id="llvm_fdo_binary-cs_profile"></a>cs_profile |  Indexed post-inlining counts to reuse alongside profile. Omit context_sensitive and workloads. Requires Bazel 9+.   | <a href="https://bazel.build/concepts/labels">Label</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-deprecation"></a>deprecation |  <a href="https://bazel.build/reference/be/common-definitions#common.deprecation">Inherited rule attribute</a>   | String; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-exec_compatible_with"></a>exec_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-exec_group_compatible_with"></a>exec_group_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_group_compatible_with">Inherited rule attribute</a>   | Dictionary: String -> List of labels; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-exec_properties"></a>exec_properties |  <a href="https://bazel.build/reference/be/common-definitions#common.exec_properties">Inherited rule attribute</a>   | <a href="https://bazel.build/rules/lib/core/dict">Dictionary: String -> String</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-features"></a>features |  <a href="https://bazel.build/reference/be/common-definitions#common.features">Inherited rule attribute</a>   | List of strings | optional |  `None`  |
| <a id="llvm_fdo_binary-output_licenses"></a>output_licenses |  <a href="https://bazel.build/reference/be/common-definitions#binary.output_licenses">Inherited rule attribute</a>   | List of strings | optional |  `None`  |
| <a id="llvm_fdo_binary-package_metadata"></a>package_metadata |  <a href="https://bazel.build/reference/be/common-definitions#common.package_metadata">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-profile"></a>profile |  An indexed LLVM .profdata file or a target producing one, in place of workloads.   | <a href="https://bazel.build/concepts/labels">Label</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-restricted_to"></a>restricted_to |  <a href="https://bazel.build/reference/be/common-definitions#common.restricted_to">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-tags"></a>tags |  <a href="https://bazel.build/reference/be/common-definitions#common.tags">Inherited rule attribute</a>   | List of strings; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-target"></a>target |  The target to optimize. Configurable labels are selected in opt mode.   | <a href="https://bazel.build/concepts/labels">Label</a> | required |  |
| <a id="llvm_fdo_binary-target_compatible_with"></a>target_compatible_with |  <a href="https://bazel.build/reference/be/common-definitions#common.target_compatible_with">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-testonly"></a>testonly |  <a href="https://bazel.build/reference/be/common-definitions#common.testonly">Inherited rule attribute</a>   | Boolean; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-toolchains"></a>toolchains |  <a href="https://bazel.build/reference/be/common-definitions#common.toolchains">Inherited rule attribute</a>   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `None`  |
| <a id="llvm_fdo_binary-visibility"></a>visibility |  The visibility to be passed to this macro's exported targets. It always implicitly includes the location where this macro is instantiated, so this attribute only needs to be explicitly set if you want the macro's targets to be additionally visible somewhere else.   | <a href="https://bazel.build/concepts/labels">List of labels</a>; <a href="https://bazel.build/reference/be/common-definitions#configurable-attributes">nonconfigurable</a> | optional |  |
| <a id="llvm_fdo_binary-workloads"></a>workloads |  One or more workloads to run on the instrumented program when profile is omitted.   | <a href="https://bazel.build/concepts/labels">List of labels</a> | optional |  `[]`  |


See the [profiling guide](../rules/experimental/README.md) for examples.
