// Walk the stack without linking pthread or dl explicitly.
#include <unwind.h>

static _Unwind_Reason_Code visit(struct _Unwind_Context *context, void *arg) {
  (void)context;
  *(int *)arg = 1;
  return _URC_END_OF_STACK;
}

int main(void) {
  int visited = 0;
  _Unwind_Backtrace(visit, &visited);
  return !visited;
}
