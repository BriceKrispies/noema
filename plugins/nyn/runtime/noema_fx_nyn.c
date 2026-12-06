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
 * The interface the other parts plug into (WG-6309: render and device; WG-6286: window and input):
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

static V fx_entry;
static int fx_ready;

static void fx_init(void) {
  if (fx_ready) return;
  nrt_lib_attach();
  fx_entry = nrt_lib_entry();
  nrt_root(&fx_entry);
  fx_ready = 1;
}

/* State-heap blocks for the descriptors a program is handed (nyn_buffer_alloc, as nyn's own file code). */
static void *fx_state_block(size_t n) { return nyn_buffer_alloc(n, 1, NYN_ARENA_STATE); }

/* One call of `fx.run`; the answer is copied to `out` (at most `cap` bytes). The answer's length. */
static uint32_t fx_call(int sel, int kind, uint64_t ident, const uint8_t *payload, uint32_t plen,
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
    else
      queued += (uint32_t)entry(command, bytes, queue);
  }
  return queued;
}

/* ---- the program host loop's entries (runtime/nyn_runtime.h, "Program host loop") ---- */

static nyn_program_envelope fx_pending_events[NYN_PROGRAM_MAX_RECORDS];
static uint8_t fx_pending_bytes[NYN_PROGRAM_BYTE_CAPACITY];
static nyn_program_queue fx_pending = {
  fx_pending_events, NYN_PROGRAM_MAX_RECORDS, 0, fx_pending_bytes, NYN_PROGRAM_BYTE_CAPACITY, 0
};

void nyn_program_preload(void) {}

void nyn_program_dispatch(const nyn_program_batch *commands) {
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

void nyn_program_take_results(nyn_program_batch *events) {
  uint32_t index;
  fx_deliver(&fx_pending,
             events->count < NYN_PROGRAM_MAX_RECORDS ? NYN_PROGRAM_MAX_RECORDS - events->count : 0u,
             events->byte_count < NYN_PROGRAM_BYTE_CAPACITY ? NYN_PROGRAM_BYTE_CAPACITY - events->byte_count : 0u);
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
