/*
 * dev_stub.c: a machine that touches no Vulkan, for the replay of recorded device commands through the
 * Noema logic and the glue (WG-6397, `scripts/devtrace.py`, `dev_smoke.c`). Every plan succeeds; a READ_BACK
 * yields zero bytes of the length the plan names. The plans are counted, so a run shows what the logic asked of
 * the machine.
 */
#include "noema_fx_device.h"

#ifndef DEV_REAL
static uint64_t stub_plans, stub_ops;
static uint8_t stub_bytes[1 << 21];
static uint64_t stub_n;

void noema_dev_exec(noema_vk_cache *cache, const uint64_t *plan, uint64_t n, noema_dev_result *out) {
  uint64_t at = 1;
  (void)cache;
  memset(out, 0, sizeof *out);
  out->ok = 1;
  stub_n = 0;
  stub_plans += 1;
  while (at + 4 <= n) {
    uint64_t code = plan[at], cnt = plan[at + 3];
    stub_ops += 1;
    if (code == 60 && cnt >= 6) stub_n = plan[at + 4 + 5] - plan[at + 4 + 4];
    at += 4 + cnt;
  }
  if (stub_n > sizeof stub_bytes) stub_n = sizeof stub_bytes;
}

const uint8_t *noema_dev_bytes(uint64_t *n) {
  *n = stub_n;
  return stub_bytes;
}

#else
static uint64_t stub_plans, stub_ops;
#endif

/* the runtime's allocator, as the file-family harness stands it in */
void *nyn_buffer_alloc(size_t bytes, size_t align, nyn_arena_kind arena_kind) {
  (void)align; (void)arena_kind;
  return malloc(bytes > 0 ? bytes : 1u);
}
void nyn_buffer_release(void *ptr, size_t bytes, nyn_arena_kind arena_kind) {
  (void)bytes; (void)arena_kind;
  free(ptr);
}

#ifndef DEV_REAL
int noema_dv_verbose(void) { return 0; }
uint64_t noema_dv_bytes_in, noema_dv_us_files, noema_dv_us_lean, noema_dv_us_machine, noema_dv_plan_words, noema_dv_steps;
uint64_t noema_dv_us_marshal, noema_dv_marshal_bytes, noema_dv_us_command, noema_dv_first_us, noema_dv_commands;
void noema_dv_log(const char *format, uint64_t a, uint64_t b, uint64_t c, uint64_t d) { (void)format; (void)a; (void)b; (void)c; (void)d; }
#endif
