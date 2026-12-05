/* Process memory counters for the benchmark harness (WG-6255).
   noema_bench_memory: IO (Array UInt64) = [working set, peak working set, pagefile (private) usage,
   peak pagefile usage], all in bytes, of the calling process.  Empty array if the query fails. */
#define PSAPI_VERSION 2
#include <lean/lean.h>
#include <windows.h>
#include <psapi.h>

lean_obj_res noema_bench_memory(lean_obj_arg w) {
  (void)w;
  PROCESS_MEMORY_COUNTERS pmc;
  lean_object *arr = lean_mk_empty_array();
  if (GetProcessMemoryInfo(GetCurrentProcess(), &pmc, sizeof pmc)) {
    arr = lean_array_push(arr, lean_uint64_to_nat((uint64_t)pmc.WorkingSetSize));
    arr = lean_array_push(arr, lean_uint64_to_nat((uint64_t)pmc.PeakWorkingSetSize));
    arr = lean_array_push(arr, lean_uint64_to_nat((uint64_t)pmc.PagefileUsage));
    arr = lean_array_push(arr, lean_uint64_to_nat((uint64_t)pmc.PeakPagefileUsage));
  }
  return lean_io_result_mk_ok(arr);
}
