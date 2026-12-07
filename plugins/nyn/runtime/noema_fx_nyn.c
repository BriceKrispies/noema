/*
 * noema_fx_nyn.c: nyn's effect executor, as a linkable part built from Noema definitions (WG-6308).
 *
 * The text compiled is, in this order: `#define NRT_LIBRARY 1`, `codegen/runtime/noema_rt.c`,
 * `codegen/runtime/noema_fx_file.c` (the OS shim), the C text the Noema backend emitted for
 * `NynPlugin.Fx.defs` (`noema-fxemit emit`), and this file. nyn's own headers are included below, so
 * the same request bytes and the same queue structures cross the same ABI as nyn's executor
 * (`executors/effect/nyn_effects.c`).
 *
 * What is Noema, and what is C. Every decision of the file family (4), the write family (6) and the
 * delivery of finished asynchronous reads is the Noema definition `fx.run` (`NynPlugin/FxFile.lean`).
 * This file only (1) marshals one command into `fx.run`'s arguments and its answer into a queue
 * event, (2) keeps nyn's family table and judges a command list before running it, (3) holds the
 * reply queue between a step's dispatch and the next step's `take_results`, and (4) lets the other
 * executor parts register their families.
 *
 * The interface the other parts plug into (WG-6309: render and device; WG-6286: window and input; the
 * operation-code form for the effect operations is in part 3 below):
 *
 *   typedef int32_t (*noema_fx_handler)(const nyn_program_envelope *command, const uint8_t *bytes,
 *                                       nyn_program_queue *queue);
 *   void noema_fx_register_family(uint32_t family, noema_fx_handler handler);
 *   int32_t noema_fx_reply(nyn_program_queue *queue, const nyn_program_envelope *command,
 *                          uint32_t kind, const uint8_t *payload, uint32_t length);
 *
 * A handler performs one command of its family, answers it with `noema_fx_reply` (or answers
 * nothing where its success is silent) and returns 1 when the command is answered, 0 when the queue
 * had no room for the reply it owes: exactly nyn's `nyn_program_handler`. A family known to the
 * table with no handler answers every command `unsupported` (kind 0xFFFFFFFF). Registering is done
 * before the first dispatch; the families the table knows are those of nyn_effects.h.
 *
 * Authority. The program is compiled with the file, stream and memory-descriptor kinds granted
 * (`NynPlugin/FxEmit.lean`): that grant is this part's authority and the only one it holds. It has
 * no network, console, clock or window kinds.
 */

#include "nyn_effects.h"
#include "nyn_runtime.h"

/* ---- part 1: calling the Noema program ---- */

static V fx_entry;  /* the closure `fx.run` */
static V fx_record; /* the program's entry value; with NOEMA_FX_ENTRY_RECORD a record whose field 0 is `fx.run` */
static int fx_ready;

static void fx_init(void) {
  if (fx_ready) return;
  nrt_lib_attach();
  fx_record = nrt_lib_entry();
  nrt_root(&fx_record);
#ifdef NOEMA_FX_ENTRY_RECORD
  fx_entry = nrt_lib_proj(fx_record, 0);
#else
  fx_entry = fx_record;
#endif
  nrt_root(&fx_entry);
  fx_ready = 1;
}

/* The program's prologue, run up to its authority admission (WG-6429): the broker of the executable calls it
 * in the process that has not been sandboxed yet.  The prologue only registers the embedded manifest; the
 * admission of the run's switches (`nrt_auth_done`) is where the broker takes over. */
void noema_fx_prologue(void) { fx_init(); }

/* State-heap blocks for the descriptors a program is handed (nyn_buffer_alloc, as nyn's own file code). */
static void *fx_state_block(size_t n) { return nyn_buffer_alloc(n, 1, NYN_ARENA_STATE); }

/* Entry-point counters (logged with the device log every 100 windows): the time and count of every entry
 * the program calls into this part, so the time the program spends outside them shows by difference. */
static void (*fxc_sink)(const char *format, uint64_t a, uint64_t b, uint64_t c, uint64_t d); /* set by the device part */
static uint64_t fxc_first_us, fxc_dispatch_us, fxc_dispatch_n, fxc_dispatch_cmds, fxc_take_us, fxc_take_n,
  fxc_hook_us, fxc_deliver_us, fxc_deliver_calls, fxc_submit_us, fxc_submit_n, fxc_submit_reqs, fxc_submit_ops_us,
  fxc_submit_ops_n, fxc_call_us, fxc_call_n, fxc_callheap_us, fxc_callheap_n, fxc_fam_us[8], fxc_fam_n[8],
  fxc_empty_steps, fxc_events_in, fxc_events_out;
extern uint64_t nfx_map_stat[8];
void noema_fxc_log(void)
{
  if (fxc_sink == NULL) return;
  uint64_t wall = fxc_first_us == 0 ? 0 : nrt_now_us() - fxc_first_us;
  uint64_t in = fxc_dispatch_us + fxc_take_us + fxc_submit_us;
  uint32_t k;
  fxc_sink(" entries: wall %llu us, inside dispatch+take_results+submit %llu us, outside (the program) %llu us\n", wall, in, wall > in ? wall - in : 0, 0);
  fxc_sink("  dispatch: %llu us over %llu calls, %llu commands;", fxc_dispatch_us, fxc_dispatch_n, fxc_dispatch_cmds, 0);
  fxc_sink(" take_results: %llu us over %llu calls (window step %llu us, delivery %llu us over", fxc_take_us, fxc_take_n, fxc_hook_us, fxc_deliver_us);
  fxc_sink(" %llu Lean calls); events out %llu\n", fxc_deliver_calls, fxc_events_out, 0, 0);
  fxc_sink("  submit_batch: %llu us over %llu calls, %llu requests;", fxc_submit_us, fxc_submit_n, fxc_submit_reqs, 0);
  fxc_sink(" request handlers %llu us over %llu\n", fxc_submit_ops_us, fxc_submit_ops_n, 0, 0);
  fxc_sink("  Lean entry calls: fx_call %llu us over %llu, fx_call_heap %llu us over %llu\n", fxc_call_us, fxc_call_n, fxc_callheap_us, fxc_callheap_n);
  fxc_sink("  file map: files %llu bytes %llu, reads from the view %llu, reads by open %llu;", nfx_map_stat[0], nfx_map_stat[1], nfx_map_stat[2], nfx_map_stat[3]);
  fxc_sink(" first map at %llu ms, prefetch finished %llu ms after it, %llu bytes touched\n", nfx_map_stat[4], nfx_map_stat[5], nfx_map_stat[6], 0);
  for (k = 0; k < 8; k += 1)
    if (fxc_fam_n[k] > 0) fxc_sink("  family slot %llu: %llu us over %llu commands\n", k, fxc_fam_us[k], fxc_fam_n[k], 0);
}

/* One call of `fx.run`; the answer is copied to `out` (at most `cap` bytes). The answer's length. */
static uint32_t fx_call_inner(int sel, int kind, uint64_t ident, const uint8_t *payload, uint32_t plen,
                        int32_t rc, int32_t rb, uint8_t *out, uint32_t cap) {
  V f, r;
  uint8_t *copy;
  const uint8_t *data;
  uint64_t n;
  fx_init();
  nfx_set_block_alloc(fx_state_block);
  copy = (uint8_t *)gc_alloc((size_t)plen + 1u);
  if (plen > 0) memcpy(copy, payload, plen);
  f = nrt_lib_apply(fx_entry, nrt_mk_int(sel));
  f = nrt_lib_apply(f, nrt_mk_int(kind));
  f = nrt_lib_apply(f, nrt_mk_bits(LK_U64, ident));
  f = nrt_lib_apply(f, nrt_mk_bytes(copy, plen));
  f = nrt_lib_apply(f, nrt_mk_int(rc));
  r = nrt_lib_apply(f, nrt_mk_int(rb));
  data = nrt_lib_bytes(r, &n);
  if (n > cap) {
    fputs("nyn: the file executor's answer does not fit its scratch\n", stderr);
    abort();
  }
  memcpy(out, data, (size_t)n);
  return (uint32_t)n;
}

static uint32_t fx_call(int sel, int kind, uint64_t ident, const uint8_t *payload, uint32_t plen,
                        int32_t rc, int32_t rb, uint8_t *out, uint32_t cap) {
  uint64_t t0 = nrt_now_us();
  uint32_t n = fx_call_inner(sel, kind, ident, payload, plen, rc, rb, out, cap);
  fxc_call_us += nrt_now_us() - t0;
  fxc_call_n += 1;
  return n;
}

/* ---- part 2: the executor ---- */

static _Noreturn void fx_die(void) {
  fflush(stderr);
  abort();
}

static const char *const fx_defect_names[] = {
  "unknown-operation", "reserved-operation", "reserved-field-not-zero", "active-not-zero-or-one",
  "payload-word-count-too-large", "payload-word-count-below-operation", "arena-reference-out-of-range",
  "identity-mismatch", "handle-slot-out-of-range", "arena-word-not-declared",
  "arena-word-is-also-handle-slot", "arena-schema-violated", "element-handle-slot-out-of-range"
};

static _Noreturn void fx_trap_defect(int32_t defect, uint64_t index) {
  const char *label = "defect-outside-the-table";
  if (defect >= 0 && defect < (int32_t)(sizeof fx_defect_names / sizeof fx_defect_names[0]))
    label = fx_defect_names[defect];
  fflush(stdout);
  fprintf(stderr, "nyn: effect-batch: %s at request %" PRIu64 "\n", label, index);
  fx_die();
}

static const char *const fx_misuse_names[] = {
  "null-batch", "null-requests", "null-results", "null-arena", "unknown-mode", "null-handles"
};

static _Noreturn void fx_trap_misuse(int32_t misuse) {
  const char *label = "misuse-outside-the-table";
  int32_t slot = misuse - NYN_EFFECT_MISUSE_FIRST;
  if (slot >= 0 && slot < NYN_EFFECT_MISUSE_COUNT) label = fx_misuse_names[slot];
  fflush(stdout);
  fprintf(stderr, "nyn: effect-batch: %s\n", label);
  fx_die();
}

typedef int32_t (*noema_fx_handler)(const nyn_program_envelope *command, const uint8_t *bytes,
                                    nyn_program_queue *queue);

int32_t noema_fx_reply(nyn_program_queue *queue, const nyn_program_envelope *command, uint32_t kind,
                       const uint8_t *payload, uint32_t length) {
  nyn_program_envelope *event;
  if (queue->count >= queue->capacity || length > queue->byte_capacity - queue->byte_count) return 0;
  if (length > 0) memcpy(queue->bytes + queue->byte_count, payload, length);
  event = &queue->events[queue->count];
  event->family = command->family;
  event->kind = kind;
  event->identity = command->identity;
  event->payload_offset = queue->byte_count;
  event->payload_length = length;
  queue->byte_count += length;
  queue->count += 1;
  return 1;
}

static int32_t fx_push_raw(nyn_program_queue *queue, uint32_t family, uint32_t kind, uint64_t identity,
                           const uint8_t *payload, uint32_t length) {
  nyn_program_envelope command;
  command.family = family;
  command.identity = identity;
  return noema_fx_reply(queue, &command, kind, payload, length);
}

static uint8_t fx_scratch[NYN_PROGRAM_BYTE_CAPACITY + 4096];

/* A command of the file or write family: the Noema definition decides everything. */
static int32_t fx_noema_family(int sel, const nyn_program_envelope *command, const uint8_t *bytes,
                               nyn_program_queue *queue) {
  const uint8_t *payload = (bytes == NULL) ? NULL : bytes + command->payload_offset;
  uint32_t length = fx_call(sel, (int)command->kind, command->identity, payload, command->payload_length,
                            (int32_t)(queue->capacity - queue->count),
                            (int32_t)(queue->byte_capacity - queue->byte_count), fx_scratch, sizeof fx_scratch);
  uint32_t kind;
  if (length < 5u) fx_die();
  if (fx_scratch[0] == 1u) return 1;  /* handled, silent */
  if (fx_scratch[0] == 2u) return 0;  /* the reply has no room */
  kind = (uint32_t)fx_scratch[1] | ((uint32_t)fx_scratch[2] << 8) | ((uint32_t)fx_scratch[3] << 16) |
         ((uint32_t)fx_scratch[4] << 24);
  return noema_fx_reply(queue, command, kind, fx_scratch + 5, length - 5u);
}

static int32_t fx_file(const nyn_program_envelope *c, const uint8_t *b, nyn_program_queue *q) {
  return fx_noema_family(0, c, b, q);
}
static int32_t fx_write(const nyn_program_envelope *c, const uint8_t *b, nyn_program_queue *q) {
  return fx_noema_family(1, c, b, q);
}

#ifdef NYN_EFFECTS_TEST_OPERATION
/* Echoes the bytes its command names (the linked test family). */
static int32_t fx_test_echo(const nyn_program_envelope *command, const uint8_t *bytes, nyn_program_queue *queue) {
  const uint8_t *payload = (bytes == NULL) ? NULL : bytes + command->payload_offset;
  return noema_fx_reply(queue, command, NYN_PROGRAM_TEST_KIND_ECHO, payload, command->payload_length);
}
#endif

typedef struct {
  uint32_t family;
  noema_fx_handler entry;
} fx_row;

/* nyn's family table (nyn_effects.c, `nyn_program_families`); a row with no handler is `unsupported`. */
static fx_row fx_families[] = {
  { NYN_PROGRAM_FAMILY_RESERVED, NULL },
  { NYN_PROGRAM_FAMILY_INPUT, NULL },
  { NYN_PROGRAM_FAMILY_WRITE, fx_write },
  { NYN_PROGRAM_FAMILY_FILE, fx_file },
  { NYN_PROGRAM_FAMILY_RENDER, NULL },
  { NYN_PROGRAM_FAMILY_DEVICE, NULL },
#ifdef NYN_EFFECTS_TEST_OPERATION
  { NYN_PROGRAM_FAMILY_TEST_LINKED, fx_test_echo },
  { NYN_PROGRAM_FAMILY_TEST_UNLINKED, NULL },
#endif
  { NYN_PROGRAM_FAMILY_WINDOW, NULL },
};
#define FX_ROWS (sizeof fx_families / sizeof fx_families[0])

/* File authority (WG-6426). The part is compiled with no file root granted: it reads and writes only
 * under the directories the embedding host names, before the first dispatch, with these calls (the
 * runtime's `nrt_allow_read`, `nrt_allow_write`, `nrt_take_switches`). A root is an absolute
 * drive-lettered or UNC path without `..`, streams or device names. The valley's executor is given its
 * three roots: the world and the shader directory to read, the output or serve directory to write.
 *
 *   int noema_fx_allow_read(const char *dir);     host.file.read, host.file.readbegin under dir
 *   int noema_fx_allow_write(const char *dir);    host.file.write, move, remove under dir
 *   const char *noema_fx_take_switches(int *argc, char **argv);   --allow-read DIR, --allow-write DIR
 *
 * The first two return 1 on success and 0 for a root `parseNative` refuses; the switches return NULL on
 * success, or the message of the refused switch. */
int noema_fx_allow_read(const char *dir) { return nrt_allow_read(dir) ? 1 : 0; }
int noema_fx_allow_write(const char *dir) { return nrt_allow_write(dir) ? 1 : 0; }
const char *noema_fx_take_switches(int *argc, char **argv) { return nrt_take_switches(argc, argv); }

void noema_fx_register_family(uint32_t family, noema_fx_handler handler) {
  size_t row;
  for (row = 0; row < FX_ROWS; row += 1) {
    if (fx_families[row].family == family && family != NYN_PROGRAM_FAMILY_RESERVED) {
      fx_families[row].entry = handler;
      return;
    }
  }
  fputs("noema: registering a family nyn's table does not hold\n", stderr);
  fx_die();
}

static size_t fx_find(uint32_t family) {
  size_t row;
  for (row = 0; row < FX_ROWS; row += 1)
    if (fx_families[row].family == family) return row;
  return FX_ROWS;
}

uint32_t nyn_effect_dispatch_commands(const nyn_program_envelope *commands, uint32_t count,
                                      const uint8_t *bytes, uint32_t byte_count, nyn_program_queue *queue) {
  uint32_t index, queued = 0;
  if (queue == NULL) fx_trap_misuse(NYN_EFFECT_MISUSE_NULL_RESULTS);
  if (count > 0 && commands == NULL) fx_trap_misuse(NYN_EFFECT_MISUSE_NULL_REQUESTS);
  if (byte_count > 0 && bytes == NULL) fx_trap_misuse(NYN_EFFECT_MISUSE_NULL_ARENA);
  /* judge the whole list before anything runs */
  for (index = 0; index < count; index += 1) {
    const nyn_program_envelope *command = &commands[index];
    if (command->family == NYN_PROGRAM_FAMILY_RESERVED || fx_find(command->family) == FX_ROWS)
      fx_trap_defect(NYN_EFFECT_DEFECT_UNKNOWN_OPERATION, index);
    if (command->payload_offset > byte_count || command->payload_length > byte_count - command->payload_offset)
      fx_trap_defect(NYN_EFFECT_DEFECT_ARENA_REFERENCE_OUT_OF_RANGE, index);
  }
  if (queue->count > queue->capacity || count > queue->capacity - queue->count) return 0;
  for (index = 0; index < count; index += 1) {
    const nyn_program_envelope *command = &commands[index];
    noema_fx_handler entry = fx_families[fx_find(command->family)].entry;
    if (entry == NULL)
      queued += (uint32_t)noema_fx_reply(queue, command, NYN_PROGRAM_KIND_UNSUPPORTED, NULL, 0);
    else {
      uint64_t t0 = nrt_now_us();
      size_t slot = fx_find(command->family) % 8;
      queued += (uint32_t)entry(command, bytes, queue);
      fxc_fam_us[slot] += nrt_now_us() - t0;
      fxc_fam_n[slot] += 1;
    }
  }
  return queued;
}


/* ---- part 3: the executor core (nyn_effects.h, "The entry" and "Read-only questions about the table") ----
 *
 * Every decision of a batch is the Noema definition `fx.run` selector 3 (NynPlugin/FxBatch.lean): the
 * eleven rules, the preparation of one answer per request, the admission of the whole batch, and the
 * test operations (selector 4). What stays C is what cannot be anything else: the caller's memory, the
 * registered handlers, "the line" (a handler runs when the request is active and the mode is EXECUTE:
 * one call site), the test handlers' standard-output line, and the process trap.
 *
 * The interface the operation parts plug into (WG-6309: render and device codes; WG-6286: window):
 *
 *   typedef void (*noema_fx_operation)(const nyn_effect_request *request, const nyn_effect_batch *batch,
 *                                      nyn_effect_result *result, void *cache);
 *   void noema_fx_register_operation(uint32_t code, noema_fx_operation handler);
 *   void noema_fx_register_cache(size_t size, void (*clear)(void *cache));
 *
 * A registered code is performable; a code with no handler is refused when a request for it is active
 * (nyn's `UNSUPPORTED`, the whole batch). `cache` is a zeroed block of the registered size (cleared by
 * `clear` when given) that lives for one `nyn_effects_submit_batch` call: nyn's frame-local procedure
 * cache, for the parts that want one. */

typedef void (*noema_fx_operation)(const nyn_effect_request *request, const nyn_effect_batch *batch,
                                   nyn_effect_result *result, void *cache);

static noema_fx_operation fx_ops[NYN_EFFECT_OPERATION_COUNT];
static void fx_ensure_operations(void);
static size_t fx_cache_size;
static void (*fx_cache_clear)(void *cache);

void noema_fx_register_operation(uint32_t code, noema_fx_operation handler) {
  if (code == 0 || code >= (uint32_t)NYN_EFFECT_OPERATION_COUNT) {
    fputs("noema: registering an operation nyn's table does not hold\n", stderr);
    fx_die();
  }
  fx_ops[code] = handler;
}

void noema_fx_register_cache(size_t size, void (*clear)(void *cache)) {
  fx_cache_size = size;
  fx_cache_clear = clear;
}

static const char *const fx_op_names[] = {
  "reserved.unregistered",
  "graphics-submission.create_instance",
  "graphics-submission.create_device",
  "graphics-submission.memory_types",
  "graphics-submission.create_image_2d",
  "graphics-submission.create_buffer",
  "graphics-submission.bind_image_memory",
  "graphics-submission.bind_buffer_memory",
  "graphics-submission.create_command_pool",
  "graphics-submission.allocate_command_buffer",
  "graphics-submission.begin_command_buffer",
  "graphics-submission.cmd_color_image_barrier",
  "graphics-submission.cmd_clear_color_image",
  "graphics-submission.cmd_copy_color_image_to_buffer",
  "graphics-submission.end_command_buffer",
  "graphics-submission.create_fence",
  "graphics-submission.queue_submit",
  "graphics-submission.wait_for_fence",
  "reserved.retired",
  "graphics-submission.create_win32_surface",
  "graphics-submission.surface_support",
  "graphics-submission.surface_capabilities",
  "graphics-submission.surface_composition",
  "graphics-submission.surface_formats",
  "graphics-submission.surface_present_modes",
  "graphics-submission.create_swapchain",
  "graphics-submission.swapchain_images",
  "graphics-submission.acquire_next_image",
  "graphics-submission.queue_present",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "graphics-submission.write_memory",
  "graphics-submission.cmd_image_barrier",
  "graphics-submission.cmd_copy_buffer",
  "graphics-submission.cmd_copy_buffer_to_color_image",
  "reserved.retired",
  "reserved.retired",
  "graphics-submission.read_memory_bulk",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "graphics-submission.timing_properties",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "reserved.retired",
  "graphics-submission.cmd_blit_color_image",
  "reserved.test_counter",
  "reserved.test_unsupported",
  "reserved.test_arena",
  "reserved.test_handle",
  "reserved.test_async_begin",
  "reserved.test_async_poll",
  "reserved.test_async_cancel",
  "reserved.test_async_acknowledge"
};

_Static_assert(sizeof(nyn_effect_request) == 96 && sizeof(nyn_effect_result) == 96,
               "the Noema definitions read 96-byte records");

static uint32_t fx_get32(const uint8_t *at) {
  return (uint32_t)at[0] | ((uint32_t)at[1] << 8) | ((uint32_t)at[2] << 16) | ((uint32_t)at[3] << 24);
}
static uint64_t fx_get64(const uint8_t *at) { return (uint64_t)fx_get32(at) | ((uint64_t)fx_get32(at + 4) << 32); }
static void fx_put64(uint8_t *at, uint64_t v) {
  uint32_t k;
  for (k = 0; k < 8; k += 1) at[k] = (uint8_t)(v >> (8 * k));
}

/* One call of `fx.run` whose payload and answer are as large as the batch: a malloc'd answer. */
static uint8_t *fx_call_heap_inner(int sel, int kind, uint64_t ident, const uint8_t *payload, size_t plen,
                             size_t *alen);
static uint8_t *fx_call_heap(int sel, int kind, uint64_t ident, const uint8_t *payload, size_t plen,
                             size_t *alen) {
  uint64_t t0 = nrt_now_us();
  uint8_t *p = fx_call_heap_inner(sel, kind, ident, payload, plen, alen);
  fxc_callheap_us += nrt_now_us() - t0;
  fxc_callheap_n += 1;
  return p;
}
static uint8_t *fx_call_heap_inner(int sel, int kind, uint64_t ident, const uint8_t *payload, size_t plen,
                             size_t *alen) {
  V f, r;
  uint8_t *copy, *out;
  const uint8_t *data;
  uint64_t n;
  fx_init();
  copy = (uint8_t *)gc_alloc(plen + 1u);
  if (plen > 0) memcpy(copy, payload, plen);
  f = nrt_lib_apply(fx_entry, nrt_mk_int(sel));
  f = nrt_lib_apply(f, nrt_mk_int(kind));
  f = nrt_lib_apply(f, nrt_mk_bits(LK_U64, ident));
  f = nrt_lib_apply(f, nrt_mk_bytes(copy, plen));
  f = nrt_lib_apply(f, nrt_mk_int(0));
  r = nrt_lib_apply(f, nrt_mk_int(0));
  data = nrt_lib_bytes(r, &n);
  out = (uint8_t *)malloc(n > 0 ? (size_t)n : 1u);
  if (out == NULL) {
    fputs("nyn: out of memory\n", stderr);
    fx_die();
  }
  if (n > 0) memcpy(out, data, (size_t)n);
  *alen = (size_t)n;
  return out;
}

/* The question of the table: one call with the operation count as the room argument. */
static size_t fx_query(int sel, uint32_t code, uint8_t *out, size_t cap) {
  uint32_t n = fx_call(sel, (int)code, 0, NULL, 0, (int32_t)NYN_EFFECT_OPERATION_COUNT, 0, out, (uint32_t)cap);
  return n;
}

uint32_t nyn_effects_operation_count(void) { return (uint32_t)NYN_EFFECT_OPERATION_COUNT; }

const char *nyn_effects_operation_name(uint32_t code) {
  return code < (uint32_t)NYN_EFFECT_OPERATION_COUNT ? fx_op_names[code] : NULL;
}

int32_t nyn_effects_is_performable(uint32_t code) {
  fx_ensure_operations();
  return (code < (uint32_t)NYN_EFFECT_OPERATION_COUNT && fx_ops[code] != NULL) ? 1 : 0;
}

int32_t nyn_effects_operation_shape(uint32_t code, uint8_t *into) {
  uint8_t row[16];
  size_t n, k;
  if (into == NULL || code >= (uint32_t)NYN_EFFECT_OPERATION_COUNT) return 0;
  n = fx_query(5, code, row, sizeof row);
  if (n < 8u) return 0;
  for (k = 0; k < 7u; k += 1) into[k] = row[k];
  return 1;
}

int32_t nyn_effects_operation_result_schema(uint32_t code) {
  uint8_t row[16];
  if (code >= (uint32_t)NYN_EFFECT_OPERATION_COUNT) return -1;
  if (fx_query(5, code, row, sizeof row) < 8u) return -1;
  return (int32_t)row[7];
}

int32_t nyn_effects_arena_schema(uint32_t id, uint16_t *into) {
  uint8_t row[32];
  size_t k;
  if (into == NULL || id >= (uint32_t)NYN_EFFECT_ARENA_SCHEMA_COUNT) return 0;
  if (fx_query(6, id, row, sizeof row) < 20u) return 0;
  for (k = 0; k < 10u; k += 1) into[k] = (uint16_t)(row[2 * k] | (row[2 * k + 1] << 8));
  return 1;
}

static const char *const fx_unchecked_rules[] = {
    "identity-mismatch: the recorded id is an unseeded FNV-1a fingerprint over "
    "the request's ordinal, its fields and the arena bytes it names "
    "(crates/nyn-effects/src/identity.rs). Checking it here would put a second "
    "implementation of the compiler's Fingerprint in a second language, which is "
    "the defect crates/nyn-bytecode/src/numeric.rs exists to prevent one tier up: "
    "two implementations of one rule eventually disagree, and the disagreement "
    "surfaces as a batch that one side calls valid and the other calls corrupt. "
    "The id is opaque to this component - it is echoed into the result and read "
    "by nothing here - so checking it would buy nothing this component needs."
};

uint32_t nyn_effects_unchecked_rule_count(void) {
  return (uint32_t)(sizeof fx_unchecked_rules / sizeof fx_unchecked_rules[0]);
}

const char *nyn_effects_unchecked_rule(uint32_t slot) {
  return slot < nyn_effects_unchecked_rule_count() ? fx_unchecked_rules[slot] : NULL;
}

/* the handle table and the arena, as the handlers read and write them */
static uint64_t fx_handle_of(const nyn_effect_batch *batch, uint64_t slot) {
  return (batch->handles == NULL || slot >= batch->handle_count) ? 0 : batch->handles[slot];
}
static void fx_handle_put(const nyn_effect_batch *batch, uint64_t slot, uint64_t value) {
  if (batch->handles == NULL || slot >= batch->handle_count) return;
  batch->handles[slot] = value;
}

#ifdef NYN_EFFECTS_TEST_OPERATION
static uint64_t fx_test_call_count;

uint64_t nyn_effects_test_calls(void) { return fx_test_call_count; }
void nyn_effects_test_reset(void) { fx_test_call_count = 0; }

/* A test operation: count the call, say so on standard output at once, and let the Noema handler
 * (selector 4) produce the result and the handle word to store. */
static void fx_test_run(uint32_t code, const char *name, const nyn_effect_request *request,
                        const nyn_effect_batch *batch, nyn_effect_result *result) {
  uint8_t *payload;
  uint8_t *answer;
  size_t plen = 200, alen = 0;
  uint64_t w0 = request->payload[0];
  fx_test_call_count += 1;
  printf("H %s\n", name);
  fflush(stdout);
  if (code == (uint32_t)NYN_EFFECT_TEST_ARENA) plen += (size_t)(w0 >> 32);
  payload = (uint8_t *)malloc(plen);
  if (payload == NULL) fx_die();
  memset(payload, 0, plen);
  memcpy(payload, request, 96);
  memcpy(payload + 96, result, 96);
  if (code >= (uint32_t)NYN_EFFECT_TEST_HANDLE) fx_put64(payload + 192, fx_handle_of(batch, w0));
  if (code == (uint32_t)NYN_EFFECT_TEST_ARENA && (w0 >> 32) > 0)
    memcpy(payload + 200, batch->bytes + (w0 & 0xFFFFFFFFu), (size_t)(w0 >> 32));
  answer = fx_call_heap(4, (int)code, fx_test_call_count, payload, plen, &alen);
  free(payload);
  if (alen != 105u) fx_die();
  memcpy(result, answer, 96);
  if (answer[104] == 1u) fx_handle_put(batch, request->payload[1], fx_get64(answer + 96));
  if (answer[104] == 2u) fx_handle_put(batch, request->payload[0], fx_get64(answer + 96));
  free(answer);
}

static void fx_test_counter(const nyn_effect_request *r, const nyn_effect_batch *b, nyn_effect_result *x, void *c) {
  (void)c;
  fx_test_run((uint32_t)(NYN_EFFECT_TEST_COUNTER), "counter", r, b, x);
}
static void fx_test_arena(const nyn_effect_request *r, const nyn_effect_batch *b, nyn_effect_result *x, void *c) {
  (void)c;
  fx_test_run((uint32_t)(NYN_EFFECT_TEST_ARENA), "arena", r, b, x);
}
static void fx_test_handle(const nyn_effect_request *r, const nyn_effect_batch *b, nyn_effect_result *x, void *c) {
  (void)c;
  fx_test_run((uint32_t)(NYN_EFFECT_TEST_HANDLE), "handle", r, b, x);
}
static void fx_test_async_begin(const nyn_effect_request *r, const nyn_effect_batch *b, nyn_effect_result *x, void *c) {
  (void)c;
  fx_test_run((uint32_t)(NYN_EFFECT_TEST_ASYNC_BEGIN), "async_begin", r, b, x);
}
static void fx_test_async_poll(const nyn_effect_request *r, const nyn_effect_batch *b, nyn_effect_result *x, void *c) {
  (void)c;
  fx_test_run((uint32_t)(NYN_EFFECT_TEST_ASYNC_POLL), "async_poll", r, b, x);
}
static void fx_test_async_cancel(const nyn_effect_request *r, const nyn_effect_batch *b, nyn_effect_result *x, void *c) {
  (void)c;
  fx_test_run((uint32_t)(NYN_EFFECT_TEST_ASYNC_CANCEL), "async_cancel", r, b, x);
}
static void fx_test_async_acknowledge(const nyn_effect_request *r, const nyn_effect_batch *b, nyn_effect_result *x, void *c) {
  (void)c;
  fx_test_run((uint32_t)(NYN_EFFECT_TEST_ASYNC_ACKNOWLEDGE), "async_acknowledge", r, b, x);
}

static void fx_register_test_operations(void) {
  fx_ops[NYN_EFFECT_TEST_COUNTER] = fx_test_counter;
  fx_ops[NYN_EFFECT_TEST_ARENA] = fx_test_arena;
  fx_ops[NYN_EFFECT_TEST_HANDLE] = fx_test_handle;
  fx_ops[NYN_EFFECT_TEST_ASYNC_BEGIN] = fx_test_async_begin;
  fx_ops[NYN_EFFECT_TEST_ASYNC_POLL] = fx_test_async_poll;
  fx_ops[NYN_EFFECT_TEST_ASYNC_CANCEL] = fx_test_async_cancel;
  fx_ops[NYN_EFFECT_TEST_ASYNC_ACKNOWLEDGE] = fx_test_async_acknowledge;
}
#endif

/* The test operations are registered the first time the table is used. */
static void fx_ensure_operations(void) {
#ifdef NYN_EFFECTS_TEST_OPERATION
  static int done;
  if (!done) {
    done = 1;
    fx_register_test_operations();
  }
#endif
}

/* nyn_effects_submit_batch: nyn's internal form, over a batch header. */
static uint64_t fx_submit_inner(const nyn_effect_batch *batch, int32_t mode, nyn_effect_result *results);
uint64_t nyn_effects_submit_batch(const nyn_effect_batch *batch, int32_t mode, nyn_effect_result *results) {
  uint64_t t0 = nrt_now_us(), n;
  if (fxc_first_us == 0) fxc_first_us = t0;
  n = fx_submit_inner(batch, mode, results);
  fxc_submit_us += nrt_now_us() - t0;
  fxc_submit_n += 1;
  if (batch != NULL) fxc_submit_reqs += batch->request_count;
  return n;
}
static uint64_t fx_submit_inner(const nyn_effect_batch *batch, int32_t mode, nyn_effect_result *results) {
  uint8_t *payload, *answer;
  size_t plen, alen = 0, k;
  uint64_t executed = 0, index;
  uint8_t *cache = NULL;

  fx_ensure_operations();
  if (batch == NULL) fx_trap_misuse(NYN_EFFECT_MISUSE_NULL_BATCH);
  if (mode != NYN_EFFECT_MODE_DRY_RUN && mode != NYN_EFFECT_MODE_EXECUTE)
    fx_trap_misuse(NYN_EFFECT_MISUSE_UNKNOWN_MODE);
  if (batch->request_count == 0) return 0;
  if (batch->requests == NULL) fx_trap_misuse(NYN_EFFECT_MISUSE_NULL_REQUESTS);
  if (results == NULL) fx_trap_misuse(NYN_EFFECT_MISUSE_NULL_RESULTS);
  if (batch->byte_count > 0 && batch->bytes == NULL) fx_trap_misuse(NYN_EFFECT_MISUSE_NULL_ARENA);
  if (batch->handle_count > 0 && batch->handles == NULL) fx_trap_misuse(NYN_EFFECT_MISUSE_NULL_HANDLES);

  plen = 192u + (size_t)batch->request_count * 96u + (size_t)batch->byte_count;
  payload = (uint8_t *)calloc(plen, 1u);
  if (payload == NULL) {
    fputs("nyn: out of memory\n", stderr);
    fx_die();
  }
  payload[0] = (uint8_t)mode;
  payload[4] = (uint8_t)NYN_EFFECT_OPERATION_COUNT;
  fx_put64(payload + 8, batch->handle_count);
  fx_put64(payload + 16, batch->byte_count);
  fx_put64(payload + 24, batch->request_count);
  payload[32] = (batch->bytes == NULL) ? 1u : 0u;
  for (k = 0; k < (size_t)NYN_EFFECT_OPERATION_COUNT; k += 1) payload[64 + k] = (fx_ops[k] != NULL) ? 1u : 0u;
  memcpy(payload + 192, batch->requests, (size_t)batch->request_count * 96u);
  if (batch->byte_count > 0)
    memcpy(payload + 192 + (size_t)batch->request_count * 96u, batch->bytes, (size_t)batch->byte_count);
  answer = fx_call_heap(3, 0, 0, payload, plen, &alen);
  free(payload);
  if (alen < 13u) fx_die();
  if (answer[0] == 1u) {
    uint32_t defect = fx_get32(answer + 1);
    uint64_t at = fx_get64(answer + 5);
    free(answer);
    fx_trap_defect((int32_t)defect, at);
  }
  if (alen != 13u + (size_t)batch->request_count * 96u) fx_die();
  memcpy(results, answer + 13, (size_t)batch->request_count * 96u);
  if (answer[0] == 2u) {
    free(answer);
    return 0; /* refused, never half-executed */
  }
  free(answer);
  if (fx_cache_size > 0) {
    cache = (uint8_t *)calloc(fx_cache_size, 1u);
    if (cache == NULL) fx_die();
    if (fx_cache_clear != NULL) fx_cache_clear(cache);
  }
  for (index = 0; index < batch->request_count; index += 1) {
    const nyn_effect_request *request = &batch->requests[index];
    /* THE LINE: runtime data decides whether an external effect occurs. The one call site. */
    if (request->active == 1 && mode == NYN_EFFECT_MODE_EXECUTE) {
      uint64_t t1 = nrt_now_us();
      fx_ops[request->operation](request, batch, &results[index], cache);
      fxc_submit_ops_us += nrt_now_us() - t1;
      fxc_submit_ops_n += 1;
      executed += 1;
    }
  }
  free(cache);
  return executed;
}

uint64_t nyn_effect_execute(const nyn_effect_request *requests, uint64_t request_count, const uint8_t *bytes,
                            uint64_t byte_count, uint64_t *handles, uint64_t handle_count,
                            nyn_effect_result *results, uint64_t result_capacity, int32_t mode) {
  nyn_effect_batch batch;
  if (result_capacity < request_count) return 0;
  batch.requests = requests;
  batch.request_count = request_count;
  batch.bytes = bytes;
  batch.byte_count = byte_count;
  batch.handles = handles;
  batch.handle_count = handle_count;
  (void)nyn_effects_submit_batch(&batch, mode, results);
  return request_count;
}

/* ---- the program host loop's entries (runtime/nyn_runtime.h, "Program host loop") ---- */

static nyn_program_envelope fx_pending_events[NYN_PROGRAM_MAX_RECORDS];
static uint8_t fx_pending_bytes[NYN_PROGRAM_BYTE_CAPACITY];
static nyn_program_queue fx_pending = {
  fx_pending_events, NYN_PROGRAM_MAX_RECORDS, 0, fx_pending_bytes, NYN_PROGRAM_BYTE_CAPACITY, 0
};

void nyn_program_preload(void) {}

static void fx_dispatch_inner(const nyn_program_batch *commands);
void nyn_program_dispatch(const nyn_program_batch *commands) {
  uint64_t t0 = nrt_now_us();
  if (fxc_first_us == 0) fxc_first_us = t0;
  fx_dispatch_inner(commands);
  fxc_dispatch_us += nrt_now_us() - t0;
  fxc_dispatch_n += 1;
  fxc_dispatch_cmds += commands->count;
}
static void fx_dispatch_inner(const nyn_program_batch *commands) {
  static nyn_program_envelope forwarded[NYN_PROGRAM_MAX_RECORDS];
  uint32_t count = 0, index, queued;
  if (commands->count > NYN_PROGRAM_MAX_RECORDS || commands->byte_count > NYN_PROGRAM_BYTE_CAPACITY) {
    fputs("nyn: a step's command list exceeds the host's batch\n", stderr);
    fx_die();
  }
  for (index = 0; index < commands->count; index += 1) {
    const nyn_program_record *record = &commands->records[index];
    if (record->family == NYN_PROGRAM_FAMILY_STOP || record->family == NYN_PROGRAM_FAMILY_OWNED ||
        record->family == NYN_PROGRAM_FAMILY_INSPECT)
      continue;
    forwarded[count].family = record->family;
    forwarded[count].kind = record->kind;
    forwarded[count].identity = record->identity;
    forwarded[count].payload_offset = record->payload_offset;
    forwarded[count].payload_length = record->payload_length;
    count += 1;
  }
  if (count == 0) return;
  queued = nyn_effect_dispatch_commands(forwarded, count, commands->bytes, (uint32_t)commands->byte_count,
                                        &fx_pending);
  if (queued != count) {
    fputs("nyn: the effect executor could not queue every reply to a step's commands\n", stderr);
    fx_die();
  }
}

/* The reads that finished since the last step join this step's replies (`nyn_aread_deliver`). */
static void fx_deliver(nyn_program_queue *queue, uint32_t max_count, uint64_t max_bytes) {
  uint8_t request[16];
  uint32_t length, at;
  uint32_t values[4];
  uint32_t k;
  values[0] = queue->capacity;
  values[1] = queue->byte_capacity;
  values[2] = max_count;
  values[3] = max_bytes > 0xFFFFFFFFu ? 0xFFFFFFFFu : (uint32_t)max_bytes;
  for (k = 0; k < 4; k += 1) {
    request[4 * k] = (uint8_t)values[k];
    request[4 * k + 1] = (uint8_t)(values[k] >> 8);
    request[4 * k + 2] = (uint8_t)(values[k] >> 16);
    request[4 * k + 3] = (uint8_t)(values[k] >> 24);
  }
  fxc_deliver_calls += 1;
  length = fx_call(2, 0, 0, request, 16, (int32_t)queue->count, (int32_t)queue->byte_count, fx_scratch,
                   sizeof fx_scratch);
  at = 5;
  while (at + 16u <= length) {
    uint32_t kind = (uint32_t)fx_scratch[at] | ((uint32_t)fx_scratch[at + 1] << 8) |
                    ((uint32_t)fx_scratch[at + 2] << 16) | ((uint32_t)fx_scratch[at + 3] << 24);
    uint64_t identity = 0;
    uint32_t plen = (uint32_t)fx_scratch[at + 12] | ((uint32_t)fx_scratch[at + 13] << 8) |
                    ((uint32_t)fx_scratch[at + 14] << 16) | ((uint32_t)fx_scratch[at + 15] << 24);
    for (k = 0; k < 8; k += 1) identity |= (uint64_t)fx_scratch[at + 4 + k] << (8 * k);
    if (at + 16u + plen > length ||
        fx_push_raw(queue, NYN_PROGRAM_FAMILY_FILE, kind, identity, fx_scratch + at + 16, plen) == 0) {
      fputs("nyn: the file executor could not queue an asynchronous read's answer\n", stderr);
      fx_die();
    }
    at += 16u + plen;
  }
}

/* A part with events of its own (the window and input part) registers a hook run once per step, before the
 * replies of the step are handed over: it appends its events to `queue`. */
static void (*fx_step_hook)(nyn_program_queue *queue);
void noema_fx_register_step(void (*hook)(nyn_program_queue *queue)) { fx_step_hook = hook; }

static void fx_take_inner(nyn_program_batch *events);
void nyn_program_take_results(nyn_program_batch *events) {
  uint64_t t0 = nrt_now_us();
  if (fxc_first_us == 0) fxc_first_us = t0;
  fx_take_inner(events);
  fxc_take_us += nrt_now_us() - t0;
  fxc_take_n += 1;
  fxc_events_out += events->count;
}
static void fx_take_inner(nyn_program_batch *events) {
  uint32_t index;
  uint64_t t0 = nrt_now_us(), t1;
  if (fx_step_hook != NULL) fx_step_hook(&fx_pending);
  t1 = nrt_now_us();
  fxc_hook_us += t1 - t0;
  fx_deliver(&fx_pending,
             events->count < NYN_PROGRAM_MAX_RECORDS ? NYN_PROGRAM_MAX_RECORDS - events->count : 0u,
             events->byte_count < NYN_PROGRAM_BYTE_CAPACITY ? NYN_PROGRAM_BYTE_CAPACITY - events->byte_count : 0u);
  fxc_deliver_us += nrt_now_us() - t1;
  if (fx_pending.count == 0) return;
  if (events->count > NYN_PROGRAM_MAX_RECORDS - fx_pending.count ||
      events->byte_count > NYN_PROGRAM_BYTE_CAPACITY - fx_pending.byte_count) {
    fputs("nyn: a step's events and its command replies exceed the host's batch\n", stderr);
    fx_die();
  }
  memcpy(events->bytes + events->byte_count, fx_pending_bytes, fx_pending.byte_count);
  for (index = 0; index < fx_pending.count; index += 1) {
    const nyn_program_envelope *event = &fx_pending_events[index];
    nyn_program_record *record = &events->records[events->count + index];
    record->family = event->family;
    record->kind = event->kind;
    record->identity = event->identity;
    record->payload_offset = (uint32_t)events->byte_count + event->payload_offset;
    record->payload_length = event->payload_length;
  }
  events->count += fx_pending.count;
  events->byte_count += fx_pending.byte_count;
  fx_pending.count = 0;
  fx_pending.byte_count = 0;
}
