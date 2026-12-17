# Private BOLT experiment

This fixture tests whether Bazel can train and rewrite an existing Linux
ELF executable. All BOLT rules are private to this experiment. Nothing
changes the default compiler or link configuration.

## Follow `:release`

1. `:app` links once with symbols and `-Wl,--emit-relocs`. It reads a seed
   from its runfiles, checks the workload argument and environment, and
   unwinds a C++ exception before returning a checksum.
2. `:training` consumes that executable and the two `llvm_workload` targets.
   Each `BoltInstrument` action runs the execution platform's `llvm-bolt`
   with the target platform's native `libbolt_rt_instr.a`. The runtime opens
   its embedded output path with truncation. Each copy therefore gets a
   distinct declared path. The path stays unmapped across both actions.
3. Each `BoltTrain` action runs its copy in the target-compatible execution
   group, using the original program's runfiles tree. The runtime reads the
   running image through `/proc/self/exe`. A successful run must leave a
   nonempty profile. `BoltMerge` runs `merge-fdata` on the execution platform.
   The single workload in `:one` skips this action.
4. `:release` runs `BoltRewrite` on the original `:app` and the merged
   profile. The private provider ties the profile to that exact Bazel
   artifact. Imported files lack this check. Even a zero stale threshold
   can accept a profile containing only unknown symbols.
5. `:release_fdo` repeats the same graph with `:app_fdo` as its input.
   The compiler's training runs finish before BOLT sees the linked product.

## Reproduce

From the repository root with Bazel 9.3.2, LLVM 23.1.6 and working remote
credentials, use Bash to run the following. Swap the execution platform
order to exercise x86-64 tools on an AArch64 application.

```bash
cpu=x86_64  # repeat with aarch64
flags=(
  --config=remote -c opt
  --platforms="//platforms:linux_${cpu}"
  --extra_toolchains=//toolchain:all
  --extra_execution_platforms=@rbe_platform//:rbe_linux_aarch64,@rbe_platform//:rbe_linux_x86_64
)
cases=(//tests/bolt:{first,release,release_fdo}_"${cpu}"_test)
bazel test "${flags[@]}" "${cases[@]}"
bazel test "${flags[@]}" --features=thin_lto --experimental_output_paths=strip "${cases[@]}"
bazel build "${flags[@]}" --output_groups=+copies,+parts //tests/bolt:{app,training,release}
bazel cquery "${flags[@]}" --output=files 'set(//tests/bolt:app //tests/bolt:training //tests/bolt:release)'
bazel aquery "${flags[@]}" 'mnemonic("Bolt.*",deps(//tests/bolt:release))'
```

The two inputs exercise 32 and 80 calls. Every sixteenth call takes the
cold branch. Expect 30 hot and 2 cold calls for the first input, 105 hot
and 7 cold after merging. ThinLTO can make the functions local, in which
case BOLT appends a numeric suffix to their names.

For an exploratory timing run, add `--nocache_test_results --test_output=all
--test_env=MEASURE=1` to the test command. The script alternates launch
order in 12 pairs. Discard the first two pairs. Compare paired changes in
loop time and whole-process time on the same worker. The 12-million-step
loop is a fixture, so timings do not predict a production speedup.
