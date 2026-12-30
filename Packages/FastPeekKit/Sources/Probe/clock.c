#include "probe.h"
#include <time.h>

double probe_awake_seconds(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9; }
