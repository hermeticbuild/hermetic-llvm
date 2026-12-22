// Use the shared unwinder without calling pthread or dl directly.
#include <unwind.h>

_Unwind_Reason_Code trace(_Unwind_Trace_Fn callback, void *arg) {
    return _Unwind_Backtrace(callback, arg);
}
