"""Workload training shared by standalone profiles and optimization wrappers."""

load(":collect_profiles.bzl", "collect_profiles")
load(":merge_profiles.bzl", "merge_profiles")

visibility("private")

def declare_training(
        name,
        *,
        profdata_name,
        program,
        library,
        workloads,
        native_base_profile,
        instrumentation = None,
        base_profdata = None,
        **kwargs):
    """Declare one training round and the target that produces its .profdata file."""
    tags = kwargs.get("tags") or []

    # Use distinct suffixes for the two rounds. Appending "_cs" to the
    # product name itself would collide with a sibling named <product>_cs.
    second_round = native_base_profile and name != profdata_name
    collection = name + ("_collect_cs" if second_round else "_collect")
    collect_profiles(
        name = collection,
        program = program,
        library = library,
        workloads = workloads,
        native_base_profile = native_base_profile,
        exec_compatible_with = kwargs.get("exec_compatible_with"),
        exec_properties = kwargs.get("exec_properties"),
        tags = tags if "manual" in tags else tags + ["manual"],
        target_compatible_with = kwargs.get("target_compatible_with"),
        testonly = kwargs.get("testonly"),
        visibility = ["//visibility:private"],
    )
    merge_profiles(
        name = profdata_name,
        collection = collection,
        base_profdata = base_profdata,
        # CS instrumentation is independent of the base mode. Overriding it
        # here would reconfigure the base through the program's toolchain.
        instrumentation = None if native_base_profile else instrumentation,
        out = name + ".profiles/" + name.split("/")[-1] + "_cs.profdata" if second_round else name + ".profdata",
        **kwargs
    )
