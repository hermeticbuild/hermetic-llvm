// Declared here instead of including coverage_lib.h: this target only reaches
// :coverage_lib through :coverage_lib_wrapper, and layering_check rejects
// headers of indirect dependencies.
int covered(int x);

int call_covered(int x) { return covered(x); }
