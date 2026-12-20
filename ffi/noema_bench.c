/* Process memory counters for the benchmark harness (WG-6255).
   noema_bench_memory: IO (Array UInt64) = [working set, peak working set, pagefile (private) usage,
   peak pagefile usage], all in bytes, of the calling process.  Empty array if the query fails.
   On Linux the four slots are resident set, peak resident set (VmHWM), data segment (VmData) and
   peak virtual size (VmPeak), read from /proc/self/status: the nearest counterparts of the
   Windows counters.  Elsewhere the array is empty, as for a failed query. */
#include <lean/lean.h>
#ifdef _WIN32
#define PSAPI_VERSION 2
#include <windows.h>
#include <psapi.h>
#elif defined(__linux__)
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#endif

lean_obj_res noema_bench_memory(lean_obj_arg w) {
  (void)w;
  lean_object *arr = lean_mk_empty_array();
#ifdef _WIN32
  PROCESS_MEMORY_COUNTERS pmc;
  if (GetProcessMemoryInfo(GetCurrentProcess(), &pmc, sizeof pmc)) {
    arr = lean_array_push(arr, lean_uint64_to_nat((uint64_t)pmc.WorkingSetSize));
    arr = lean_array_push(arr, lean_uint64_to_nat((uint64_t)pmc.PeakWorkingSetSize));
    arr = lean_array_push(arr, lean_uint64_to_nat((uint64_t)pmc.PagefileUsage));
    arr = lean_array_push(arr, lean_uint64_to_nat((uint64_t)pmc.PeakPagefileUsage));
  }
#elif defined(__linux__)
  static const char *keys[4] = {"VmRSS:", "VmHWM:", "VmData:", "VmPeak:"};
  uint64_t vals[4] = {0, 0, 0, 0};
  int found = 0;
  FILE *f = fopen("/proc/self/status", "r");
  if (f) {
    char line[256];
    while (fgets(line, sizeof line, f)) {
      for (int i = 0; i < 4; ++i) {
        size_t n = strlen(keys[i]);
        unsigned long long kb;
        if (strncmp(line, keys[i], n) == 0 && sscanf(line + n, "%llu", &kb) == 1) {
          vals[i] = (uint64_t)kb * 1024u;
          found |= 1 << i;
        }
      }
    }
    fclose(f);
  }
  if (found == 15) {
    for (int i = 0; i < 4; ++i) arr = lean_array_push(arr, lean_uint64_to_nat(vals[i]));
  }
#endif
  return lean_io_result_mk_ok(arr);
}
