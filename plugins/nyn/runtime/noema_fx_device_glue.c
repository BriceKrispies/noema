/*
 * noema_fx_device_glue.c: the device family (program family 11) and effect codes 55 and 65 (WG-6397).
 *
 * Part of the one executor object. The text compiled is, in this order: `#define NRT_LIBRARY 1`,
 * `codegen/runtime/noema_rt.c`, `noema_win.c`, `noema_fx_file.c`, the C text the Noema backend emitted for the
 * combined program (`noema-fxdevemit emit`), `plugins/nyn/runtime/noema_fx_nyn.c` (the executor core),
 * `codegen/runtime/noema_fx_vk.c` (the Vulkan shim), `noema_fx_device.c` (the machine) and this file.
 * Section 11 of `docs/design/p8-runtime-port.md` is the contract.
 *
 * What is Noema and what is C. Every decision of a device command is a Noema definition (`FxDevSess.lean`:
 * `devPrepare`, `devStep`, `devFinish`): the payload gates, the decoding, every refusal, the session table and
 * the reply. This file (1) copies a command's payload into the program as an array of numbers and the answer
 * back out, (2) reads the files and host memory the program asks for (`devPrepare`), (3) runs the machine plan
 * `devStep` returns and gives `devFinish` the machine's failure, (4) keeps the session value rooted between
 * commands, and (5) holds the two effect operations of codes 55 and 65, whose few checks are the nyn ones
 * (`nyn_effect_bulk.h`, `nyn_effect_timing.h`) and which reach Vulkan only through `noema_vkXxx`.
 */

#include "noema_fx_device.h"

/* ---- marshalling ---- */

static V dv_sess;
static V dv_small; /* the numbers 0..255, one shared array: a byte becomes a pointer, not an allocation */
static int dv_ready;
static noema_vk_cache dv_cache;
static noema_vk_cache dv_ops_cache; /* codes 55 and 65 */
static uint8_t dv_reply[NYN_PROGRAM_BYTE_CAPACITY + 4096];

static uint64_t dv_now_us(void);
static void dv_init(void) {
  uint32_t k;
  if (dv_ready) return;
  fx_init();
  dv_small = nrt_p_arrEmpty();
  for (k = 0; k < 256; k += 1) dv_small = nrt_p_arrPush(dv_small, nrt_mk_int(k));
  nrt_root(&dv_small);
  nrt_root(&dv_sess);
  noema_vk_cache_clear(&dv_cache);
  dv_sess = nrt_lib_apply(nrt_lib_proj(fx_record, 1), nrt_mk_int(0));
  nrt_clock_us = dv_now_us;
  dv_ready = 1;
}

static uint64_t dv_now_us(void);
static V dv_bytes_array(const uint8_t *b, uint64_t n) {
  V *small = arr_items(dv_small);
  V *items = (V *)malloc((n ? n : 1) * sizeof(V));
  V a;
  uint64_t k, t0 = dv_now_us();
  if (items == NULL) return nrt_p_arrEmpty();
  for (k = 0; k < n; k += 1) items[k] = small[b[k]];
  a = nrt_arr_from(items, n);
  free(items);
  noema_dv_us_marshal += dv_now_us() - t0;
  noema_dv_marshal_bytes += n;
  return a;
}

/* Where the time goes: microseconds in the Lean definitions and in the machine, plan words run, Lean calls (logged
 * every 100 windows). */
extern uint64_t noema_dv_bytes_in, noema_dv_us_files, noema_dv_us_lean, noema_dv_us_machine, noema_dv_plan_words, noema_dv_steps;
/* marshalling between bytes and Noema arrays, the time inside dv_command, and the first command's time */
extern uint64_t noema_dv_us_marshal, noema_dv_marshal_bytes, noema_dv_us_command, noema_dv_first_us, noema_dv_commands;
static uint64_t dv_now_us(void) {
  LARGE_INTEGER f, t;
  QueryPerformanceFrequency(&f);
  QueryPerformanceCounter(&t);
  return (uint64_t)(t.QuadPart * 1000000ull / f.QuadPart);
}

static V dv_call(V f, int n, const V *args) {
  int k;
  uint64_t t0 = dv_now_us();
  for (k = 0; k < n; k += 1) f = nrt_lib_apply(f, args[k]);
  noema_dv_us_lean += dv_now_us() - t0;
  noema_dv_steps += 1;
  return f;
}

static uint64_t dv_item(V a, uint64_t i) { return (uint64_t)nrt_lib_int(arr_items(a)[i]); }

/* One Noema number array to bytes (each element below 256). */
static uint64_t dv_array_bytes(V a, uint8_t *out, uint64_t cap) {
  uint64_t n = arr_len(a), k, t0 = dv_now_us();
  if (n > cap) {
    fputs("nyn: a device reply does not fit its buffer\n", stderr);
    fx_die();
  }
  for (k = 0; k < n; k += 1) out[k] = (uint8_t)dv_item(a, k);
  noema_dv_us_marshal += dv_now_us() - t0;
  noema_dv_marshal_bytes += n;
  return n;
}

/* A file the program named, as an array of bytes; a missing file is the empty array. */
static V dv_read_file(const uint8_t *path, uint64_t n) {
  char name[1024];
  FILE *f;
  uint8_t chunk[65536];
  V *items = NULL;
  size_t len = 0, cap = 0, got;
  V a;
  if (n == 0 || n >= sizeof name) return nrt_p_arrEmpty();
  memcpy(name, path, (size_t)n);
  name[n] = 0;
  f = fopen(name, "rb");
  if (f == NULL) return nrt_p_arrEmpty();
  noema_dv_bytes_in += 0;
  while ((got = fread(chunk, 1, sizeof chunk, f)) > 0) {
    V *small = arr_items(dv_small);
    size_t k;
    if (len + got > cap) {
      cap = cap ? 2 * cap : 65536;
      while (cap < len + got) cap *= 2;
      items = (V *)realloc(items, cap * sizeof(V));
      if (items == NULL) { fclose(f); return nrt_p_arrEmpty(); }
    }
    for (k = 0; k < got; k += 1) items[len + k] = small[chunk[k]];
    len += got;
  }
  fclose(f);
  a = nrt_arr_from(items, len);
  free(items);
  return a;
}

/* The requests of `devPrepare` ([0] empty, [1, n, path], [2, address, length]) answered, in order. */
static V dv_files(V requests, V files) {
  uint64_t n = arr_len(requests), at = 0, k;
  while (at < n) {
    uint64_t code = dv_item(requests, at);
    if (code == 1 && at + 2 <= n) {
      uint64_t len = dv_item(requests, at + 1);
      uint8_t path[1024];
      if (len >= sizeof path || at + 2 + len > n) break;
      for (k = 0; k < len; k += 1) path[k] = (uint8_t)dv_item(requests, at + 2 + k);
      files = nrt_p_arrPush(files, dv_read_file(path, len));
      at += 2 + len;
    } else if (code == 2 && at + 3 <= n) {
      uint64_t address = dv_item(requests, at + 1), len = dv_item(requests, at + 2);
      noema_dv_bytes_in += len;
      files = nrt_p_arrPush(files, dv_bytes_array((const uint8_t *)(uintptr_t)address, len));
      at += 3;
    } else {
      files = nrt_p_arrPush(files, nrt_p_arrEmpty());
      at += 1;
    }
  }
  return files;
}

static uint64_t dv_u64(const uint8_t *p) {
  uint64_t v = 0;
  int k;
  for (k = 7; k >= 0; k -= 1) v = (v << 8) | p[k];
  return v;
}

static void dv_put64(uint8_t *p, uint64_t v) {
  int k;
  for (k = 0; k < 8; k += 1) p[k] = (uint8_t)(v >> (8 * k));
}

/* Runs ops `ops[from..to)` (a Noema array, without the session word) for session `sid`. */
static void dv_run(V ops, uint64_t from, uint64_t to, uint64_t sid, noema_dev_result *r) {
  uint64_t k;
  uint64_t *plan = (uint64_t *)malloc((size_t)(to - from + 1) * sizeof(uint64_t));
  if (plan == NULL) {
    fputs("nyn: out of memory\n", stderr);
    fx_die();
  }
  plan[0] = sid;
  {
    uint64_t t1 = dv_now_us();
    for (k = from; k < to; k += 1) plan[k - from + 1] = dv_item(ops, k);
    noema_dv_us_marshal += dv_now_us() - t1;
    noema_dv_marshal_bytes += (to - from) * 8;
  }
  {
    uint64_t t0 = dv_now_us();
    noema_dev_exec(&dv_cache, plan, to - from + 1, r);
    noema_dv_us_machine += dv_now_us() - t0;
    noema_dv_plan_words += to - from + 1;
  }
  free(plan);
}

/* The reply `out` carries (`reply`, or `tail` once its plan has run) to a queue event. */
static int32_t dv_send(const nyn_program_envelope *command, nyn_program_queue *queue, V reply, int mode,
                       const noema_dev_result *r) {
  uint64_t n = dv_array_bytes(reply, dv_reply, sizeof dv_reply);
  uint32_t kind;
  if (n == 0) fx_die();
  kind = (uint32_t)dv_item(reply, 0); /* a kind can exceed a byte (the unsupported marker) */
  if (mode == 2 && n >= 1 + 32) dv_put64(dv_reply + 1 + 24, r->gpu_ns);
  if (mode == 3 && n >= 1 + 16) dv_put64(dv_reply + 1 + 8, r->gpu_ns);
  if (mode == 1) {
    uint64_t got = 0;
    const uint8_t *bytes = noema_dev_bytes(&got);
    if (n + got > sizeof dv_reply) fx_die();
    if (got > 0) memcpy(dv_reply + n, bytes, (size_t)got);
    n += got;
  }
  if (noema_dv_verbose() || kind == 18 || kind == 11 || kind == 40 || kind == 17 || kind == 0xFFFFFFFFu) noema_dv_log("  reply kind %llu length %llu word0 %llu\n", kind, n - 1, n >= 9 ? dv_u64(dv_reply + 1) : 0, 0);
  return noema_fx_reply(queue, command, kind, dv_reply + 1, (uint32_t)(n - 1));
}

/* One command of family 11. */
static int32_t dv_command_inner(const nyn_program_envelope *command, const uint8_t *bytes, nyn_program_queue *queue);
static int32_t dv_command(const nyn_program_envelope *command, const uint8_t *bytes, nyn_program_queue *queue) {
  uint64_t t0 = dv_now_us();
  int32_t r;
  if (noema_dv_first_us == 0) noema_dv_first_us = t0;
  r = dv_command_inner(command, bytes, queue);
  noema_dv_us_command += dv_now_us() - t0;
  noema_dv_commands += 1;
  return r;
}
static int32_t dv_command_inner(const nyn_program_envelope *command, const uint8_t *bytes, nyn_program_queue *queue) {
  const uint8_t *payload = (bytes == NULL) ? NULL : bytes + command->payload_offset;
  V p, files, requests, out, before, args[8], ops, tail, finish;
  uint64_t sid, n, at, failed_op = 0;
  int mode;
  noema_dev_result r;
  uint32_t kind = command->kind;
  int32_t room = (int32_t)(queue->byte_capacity - queue->byte_count);

  dv_init();
  if (noema_dv_verbose() || (kind != 27 && kind != 38 && kind != 28 && kind != 4)) noema_dv_log("command kind %llu identity %llu payload %llu\n", kind, command->identity, command->payload_length, 0);
  nfx_set_block_alloc(fx_state_block);
  p = dv_bytes_array(payload, payload == NULL ? 0 : command->payload_length);
  before = dv_sess;
  files = nrt_p_arrEmpty();
  for (;;) {
    args[0] = dv_sess;
    args[1] = nrt_mk_int(kind);
    args[2] = p;
    args[3] = files;
    requests = dv_call(nrt_lib_proj(fx_record, 2), 4, args);
    if (arr_len(requests) == 0) break;
    {
      uint64_t t0 = dv_now_us();
      files = dv_files(requests, files);
      noema_dv_us_files += dv_now_us() - t0;
    }
  }
  args[0] = dv_sess;
  args[1] = nrt_mk_int(kind);
  args[2] = p;
  args[3] = files;
  args[4] = nrt_mk_int(room < 0 ? 0 : room);
  out = dv_call(nrt_lib_proj(fx_record, 3), 5, args);
  dv_sess = nrt_lib_proj(out, 0);
  ops = nrt_lib_proj(out, 2);
  if (arr_len(ops) == 0) return dv_send(command, queue, nrt_lib_proj(out, 1), 0, &r);
  tail = nrt_lib_proj(out, 3);
  mode = (int)nrt_lib_int(nrt_lib_proj(out, 4));
  sid = (uint64_t)nrt_lib_int(nrt_lib_proj(out, 5));
  memset(&r, 0, sizeof r);
  n = arr_len(ops);
  at = 0;
  /* a pending-write flush (code 5, four words) runs as its own plan, so its failure is told apart */
  if (dv_item(ops, 0) == 5) {
    at = 4;
    dv_run(ops, 0, 4, sid, &r);
    if (r.ok == 0) {
      failed_op = 5;
      goto failed;
    }
  }
  if (at < n) {
    dv_run(ops, at, n, sid, &r);
    if (r.ok == 0) goto failed;
  }
  return dv_send(command, queue, tail, mode, &r);
failed:
  args[0] = before;
  args[1] = nrt_mk_int(kind);
  args[2] = p;
  args[3] = nrt_mk_int(failed_op);
  args[4] = nrt_mk_int(r.phase);
  args[5] = nrt_mk_int(r.reason);
  args[6] = nrt_mk_int(r.index);
  args[7] = nrt_mk_int((uint32_t)r.native);
  finish = dv_call(nrt_lib_proj(fx_record, 4), 8, args);
  dv_sess = nrt_lib_proj(finish, 0);
  ops = nrt_lib_proj(finish, 2);
  if (arr_len(ops) > 0) {
    noema_dev_result ignored;
    dv_run(ops, 0, arr_len(ops), (uint64_t)nrt_lib_int(nrt_lib_proj(finish, 5)), &ignored);
    return dv_send(command, queue, nrt_lib_proj(finish, 3), 0, &r);
  }
  return dv_send(command, queue, nrt_lib_proj(finish, 1), 0, &r);
}

/* ---- effect codes 55 and 65: nyn_effect_bulk.h and nyn_effect_timing.h ---- */

enum { DV_F_NONE = 1, DV_F_UNSUPPORTED = 3, DV_F_NOT_FOUND = 5, DV_F_UNAVAILABLE = 6, DV_F_REJECTED = 7,
       DV_F_EXHAUSTED = 8, DV_F_LOST = 10, DV_F_FAULTED = 11 };

/* nyn's `nyn_vk_outcomes`: the category of a VkResult. */
static uint8_t dv_category(int32_t status) {
  switch (status) {
    case 0: case 5: case 1000001003: return DV_F_NONE;
    case 2: case 1: case -5: case -1000001004: case -1000000001: return DV_F_UNAVAILABLE;
    case -1: case -2: case -10: return DV_F_EXHAUSTED;
    case -6: case -7: case -9: case -8: return DV_F_NOT_FOUND;
    case -4: case -1000000000: case -1000255000: return DV_F_LOST;
    default: return DV_F_FAULTED;
  }
}

typedef struct { uint64_t seen, errors, validation, validation_errors; } dv_tally;

static uint32_t __stdcall dv_message(uint32_t severity, uint32_t types, const void *data, void *user) {
  dv_tally *t = (dv_tally *)user;
  (void)data;
  if (t == NULL) return 0;
  t->seen += 1;
  if (types & 2u) t->validation += 1;
  if (severity & 0x1000u) {
    t->errors += 1;
    if (types & 2u) t->validation_errors += 1;
  }
  return 0;
}

typedef struct {
  int32_t sType;
  const void *pNext;
  uint32_t flags, severity, types;
  void *callback, *user;
} dv_messenger_info;

typedef struct {
  void *instance;
  dv_tally tally;
  uint64_t messenger;
  noema_vk_cache *cache;
} dv_session;

static uint64_t dv_handle(const nyn_effect_batch *batch, uint64_t slot) {
  return (batch->handles == NULL || slot >= batch->handle_count) ? 0 : batch->handles[slot];
}

/* nyn_vk_session_begin: the instance of slot word 0 and a debug messenger watching it. */
static uint8_t dv_session_open(const nyn_effect_request *request, const nyn_effect_batch *batch, uint32_t severity,
                               uint32_t types, noema_vk_cache *cache, dv_session *s) {
  dv_messenger_info info;
  memset(s, 0, sizeof *s);
  s->cache = cache;
  s->instance = (void *)(uintptr_t)dv_handle(batch, request->payload[0]);
  if (s->instance == NULL) return DV_F_NOT_FOUND;
  if (noema_vk_proc(cache, NOEMA_VK_SLOT_GETINSTANCEPROCADDR) == NULL) return DV_F_NOT_FOUND;
  if (severity == 0u) return DV_F_NONE;
  memset(&info, 0, sizeof info);
  info.sType = 1000128004;
  info.severity = severity;
  info.types = types;
  info.callback = (void *)dv_message;
  info.user = &s->tally;
  if (noema_vkCreateDebugUtilsMessengerEXT(cache, s->instance, &info, NULL, &s->messenger) != 0 || s->messenger == 0) {
    s->messenger = 0;
    return DV_F_UNSUPPORTED;
  }
  return DV_F_NONE;
}

static void dv_session_close(dv_session *s) {
  if (s->messenger != 0) noema_vkDestroyDebugUtilsMessengerEXT(s->cache, s->instance, s->messenger, NULL);
  s->messenger = 0;
}

static void dv_report(const dv_session *s, uint32_t first, nyn_effect_result *result) {
  result->payload[first + 0] = s->tally.errors;
  result->payload[first + 1] = s->tally.validation_errors;
  result->payload[first + 2] = s->tally.validation;
  result->payload[first + 3] = s->tally.seen;
  result->payload_words = (uint8_t)(first + 4);
}

static void dv_read_memory_bulk(const nyn_effect_request *request, const nyn_effect_batch *batch,
                                nyn_effect_result *result, void *unused) {
  dv_session s;
  uint64_t packed = request->payload[7];
  uint8_t failure;
  int32_t status = 0;
  uint8_t entered = 0;
  uint64_t done = 0;
  void *device = (void *)(uintptr_t)dv_handle(batch, request->payload[1]);
  uint64_t memory = dv_handle(batch, request->payload[2]);
  uint64_t offset = request->payload[3];
  uint64_t length = request->payload[4] & 0xFFFFFFFFu;
  uint64_t capacity = request->payload[4] >> 32;
  uint64_t destination = dv_handle(batch, request->payload[5]);
  uint64_t allocated = request->payload[6];
  (void)unused;
  noema_vk_cache_clear(&dv_ops_cache);
  failure = dv_session_open(request, batch, (uint32_t)(packed & 0xFFFFu), (uint32_t)((packed >> 16) & 0xFFFFu), &dv_ops_cache, &s);
  if (failure == DV_F_NONE) {
    if (device == NULL || memory == 0 || destination == 0) failure = DV_F_NOT_FOUND;
    else if (length == 0 || offset > allocated || length > allocated - offset) failure = DV_F_REJECTED;
    else if (length > capacity) failure = DV_F_REJECTED;
    else {
      void *address = NULL;
      uint64_t range[5];
      uint64_t k;
      status = noema_vkMapMemory(&dv_ops_cache, device, memory, 0, 0xFFFFFFFFFFFFFFFFull, 0, &address);
      entered = 1;
      if (status != 0 || address == NULL) {
        failure = (status != 0) ? dv_category(status) : DV_F_UNAVAILABLE;
      } else {
        range[0] = 6; /* VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE (sType, pNext, memory, offset, size) */
        range[1] = 0;
        range[2] = memory;
        range[3] = 0;
        range[4] = 0xFFFFFFFFFFFFFFFFull;
        (void)noema_vkInvalidateMappedMemoryRanges(&dv_ops_cache, device, 1, range);
        for (k = 0; k < length; k += 1) ((uint8_t *)(uintptr_t)destination)[k] = ((const uint8_t *)address)[offset + k];
        noema_vkUnmapMemory(&dv_ops_cache, device, memory);
        done = length;
        failure = DV_F_NONE;
      }
    }
  }
  dv_session_close(&s);
  result->failure = failure;
  result->native_code = status;
  result->native_known = entered;
  result->payload[0] = done;
  dv_report(&s, 1, result);
}

static uint8_t dv_physical_at(const dv_session *s, uint32_t index, void **into) {
  void *physical[16];
  uint32_t available = 0, written;
  int32_t status;
  *into = NULL;
  memset(physical, 0, sizeof physical);
  status = noema_vkEnumeratePhysicalDevices(s->cache, s->instance, &available, NULL);
  if (status != 0) return dv_category(status);
  if (index >= available) return DV_F_NOT_FOUND;
  written = available > 16u ? 16u : available;
  status = noema_vkEnumeratePhysicalDevices(s->cache, s->instance, &written, physical);
  if (status != 0 && status != 5) return dv_category(status);
  if (index >= written || physical[index] == NULL) return DV_F_NOT_FOUND;
  *into = physical[index];
  return DV_F_NONE;
}

static void dv_timing_properties(const nyn_effect_request *request, const nyn_effect_batch *batch,
                                 nyn_effect_result *result, void *unused) {
  dv_session s;
  uint8_t failure;
  uint8_t entered = 0;
  uint64_t extra[4] = { 0, 0, 0, 0 };
  (void)unused;
  noema_vk_cache_clear(&dv_ops_cache);
  failure = dv_session_open(request, batch, (uint32_t)request->payload[3], (uint32_t)request->payload[4], &dv_ops_cache, &s);
  if (failure == DV_F_NONE) {
    void *physical = NULL;
    uint32_t family = (uint32_t)request->payload[2];
    failure = dv_physical_at(&s, (uint32_t)request->payload[1], &physical);
    if (failure == DV_F_NONE) {
      uint8_t buffer[1024];
      uint32_t rows[16][6];
      uint32_t available = 0, compute_and_graphics, storage_range;
      float period;
      memset(buffer, 0, sizeof buffer);
      noema_vkGetPhysicalDeviceProperties(&dv_ops_cache, physical, buffer);
      entered = 1;
      memcpy(&period, buffer + 720, sizeof period);
      memcpy(&compute_and_graphics, buffer + 716, sizeof compute_and_graphics);
      memcpy(&storage_range, buffer + 324, sizeof storage_range);
      noema_vkGetPhysicalDeviceQueueFamilyProperties(&dv_ops_cache, physical, &available, NULL);
      if (available == 0 || family >= available) failure = DV_F_REJECTED;
      else {
        if (available > 16u) available = 16u;
        if (family >= available) failure = DV_F_REJECTED;
        else {
          memset(rows, 0, sizeof rows);
          noema_vkGetPhysicalDeviceQueueFamilyProperties(&dv_ops_cache, physical, &available, rows);
          extra[0] = (period > 0.0f) ? (uint64_t)((double)period * 1e6 + 0.5) : 0u;
          extra[1] = rows[family][2];
          extra[2] = (compute_and_graphics != 0u) ? 1u : 0u;
          extra[3] = (uint64_t)storage_range;
        }
      }
    }
  }
  dv_session_close(&s);
  result->failure = failure;
  result->native_code = 0;
  result->native_known = entered;
  result->payload[0] = extra[0];
  result->payload[1] = extra[1];
  result->payload[2] = extra[2];
  result->payload[3] = extra[3];
  dv_report(&s, 4, result);
}

/* ---- window (family 3) and input (family 2): the adapter `nyn_window_input.c` over the shim `noema_win.c` ----
 *
 * The adapter speaks nyn's envelopes; this part only gives it a place to put its replies and events (the queue
 * of the command, or the step's pending queue), the placement policy (`window.place`, a Noema definition: the
 * entry's field 5, `window.placeArr`), and storage descriptors (an address of the program's state heap). */

int nwin_info(int64_t h, int64_t out[16]);
int nwin_place(int64_t h, int64_t x, int64_t y, int64_t width, int64_t height, int64_t style);

static nynw_state dv_win;
static nyn_program_queue *dv_win_queue;

static void dv_win_emit(void *ctx, uint32_t family, uint32_t kind, uint64_t identity, const uint8_t *payload,
                        uint32_t length) {
  (void)ctx;
  if (dv_win_queue == NULL || fx_push_raw(dv_win_queue, family, kind, identity, payload, length) == 0) {
    fputs("nyn: the window executor could not queue a reply or an event\n", stderr);
    fx_die();
  }
}

/* `window.place` on the facts the shim reports; 0 when placed. */
static int dv_win_place(void *ctx, int64_t handle, int64_t width, int64_t height) {
  int64_t info[16];
  V facts, args[5], place;
  int k;
  (void)ctx;
  dv_init();
  if (nwin_info(handle, info) != 0) return 1;
  facts = nrt_p_arrEmpty();
  for (k = 0; k < 16; k += 1) facts = nrt_p_arrPush(facts, nrt_mk_int(info[k]));
  args[0] = nrt_mk_int(handle);
  args[1] = facts;
  args[2] = nrt_mk_int(width);
  args[3] = nrt_mk_int(height);
  args[4] = nrt_mk_int(0);
  place = dv_call(nrt_lib_proj(fx_record, 5), 5, args);
  return nwin_place(nrt_lib_int(nrt_lib_proj(place, 0)), nrt_lib_int(nrt_lib_proj(place, 1)),
                    nrt_lib_int(nrt_lib_proj(place, 2)), nrt_lib_int(nrt_lib_proj(place, 3)),
                    nrt_lib_int(nrt_lib_proj(place, 4)), nrt_lib_int(nrt_lib_proj(place, 5))) == 0 ? 0 : 1;
}

static const uint8_t *dv_win_resolve(void *ctx, uint64_t address, uint64_t length) {
  (void)ctx;
  return (address == 0 || length == 0) ? NULL : (const uint8_t *)(uintptr_t)address;
}

static void dv_win_setup(void) {
  if (dv_win.emit != NULL) return;
  dv_win.emit = dv_win_emit;
  dv_win.place = dv_win_place;
  dv_win.resolve = dv_win_resolve;
}

static int32_t dv_window_command(const nyn_program_envelope *command, const uint8_t *bytes, nyn_program_queue *queue) {
  const uint8_t *payload = (bytes == NULL) ? NULL : bytes + command->payload_offset;
  dv_win_setup();
  dv_win_queue = queue;
  if (nynw_command(&dv_win, command->family, command->kind, command->identity, payload, command->payload_length) == 0)
    return noema_fx_reply(queue, command, NYN_PROGRAM_KIND_UNSUPPORTED, NULL, 0);
  return 1;
}

static void dv_win_step(nyn_program_queue *queue) {
  dv_win_setup();
  dv_win_queue = queue;
  nynw_step(&dv_win);
}

/* The registrations, before the first dispatch of the host. */
static void __attribute__((constructor)) dv_register(void) {
  noema_fx_register_family(NYN_PROGRAM_FAMILY_DEVICE, dv_command);
  noema_fx_register_family(NYN_PROGRAM_FAMILY_INPUT, dv_window_command);
  noema_fx_register_family(NYN_PROGRAM_FAMILY_WINDOW, dv_window_command);
  noema_fx_register_step(dv_win_step);
  nrt_clock_us = dv_now_us;
  fxc_sink = noema_dv_log;
  noema_fx_register_operation(55, dv_read_memory_bulk);
  noema_fx_register_operation(65, dv_timing_properties);
}
