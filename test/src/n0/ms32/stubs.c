/* the harness has no collector: the safe region is a no-op, and there is no thread context */
#include <stddef.h>
_Thread_local void *nthr_current = NULL;
int  nthr_safe_begin(void) { return 0; }
void nthr_safe_end(int incoming) { (void) incoming; }
