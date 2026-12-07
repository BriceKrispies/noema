/*
 * noema_tel.c: telemetry of a Noema-built program: spans, counters and a sampling profiler (WG-6472).
 *
 * Where it goes: the FIRST text of an executor unit (before `noema_rt.c`), under `#define NOEMA_TEL 1`.  Without
 * NOEMA_TEL every `NTEL_*` macro is empty (`noema_rt.c` defines the empty forms), so a unit built without it is
 * byte for byte what it was.  The whole thing lives in the executor role of the PE policy (`Noema.Pe.nynExecutorAllow`
 * names the few OS functions it adds); the program role keeps no OS function.
 *
 * Off by default.  `--telemetry FILE` (read by `nrt_take_switches` next to the access switches) turns it on, and
 * `--telemetry-hz N` sets the sampling rate (default 1000).  FILE must lie under an `--allow-write` root: it is opened
 * by the gate-checked file opener (`nfx_fopen`, kind 25), as every file the program writes.  Off: one byte test per
 * span edge and no thread.
 *
 * Recording.  The program thread (the one that first reaches the executor's entry points) owns ring 0, the
 * sampler thread ring 1, the telemetry thread ring 2.  A ring is a single-producer single-consumer queue of fixed
 * 16-byte events in a buffer made at start; the producer stores the event and then publishes the head (release), and
 * never waits: a full ring counts a drop and returns.  The producer does not format, allocate or write.  One
 * telemetry thread drains every ring into the trace file.  A span edge costs an `rdtsc` and three stores.
 *
 * Trace file: little-endian 16-byte records.
 *   record 0 (raw):   "NMATEL01", u32 0, u32 version (1)
 *   event:            u64 t (TSC ticks) | u16 name | u8 kind | u8 ring | u32 arg
 *   kinds:  1 begin, 2 end (arg: optional value), 3 counter (arg: value), 4 sample (name: frames that follow, arg: ip
 *           as an offset from the image base, 0xFFFFFFFF outside the image), 5 frame (arg: return address offset),
 *           6 name definition (name: id, arg: length; ceil(len/16) raw records of text follow), 7 ring definition
 *           (name: OS thread id low 16 bits, ring in `ring`, arg: OS thread id; then a name definition record
 *           with id 0xFFFF in text form), 8 clock A (t: TSC), 9 clock B (t: QPC in nanoseconds; the pair A,B is one
 *           reading), 10 dropped (ring, arg: records lost), 11 end (arg: records written), 12 image (t: image
 *           size, arg: image base low 32 bits; the following record's t: image base).
 *   Truncated files are valid: the drain writes at least every 250 ms and the reader stops at a short record.
 */
#ifndef NOEMA_TEL_C
#define NOEMA_TEL_C
#ifdef NOEMA_TEL

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <windows.h>
#include <intrin.h>

enum { NTEL_BEGIN_K = 1, NTEL_END_K = 2, NTEL_COUNT_K = 3, NTEL_SAMPLE_K = 4, NTEL_FRAME_K = 5, NTEL_NAME_K = 6,
       NTEL_RING_K = 7, NTEL_CLKA_K = 8, NTEL_CLKB_K = 9, NTEL_DROP_K = 10, NTEL_STOP_K = 11, NTEL_IMAGE_K = 12,
       NTEL_READ_K = 13, NTEL_READX_K = 14, NTEL_PATH_K = 15 };

/* The fixed names; ranges of names follow (per family, per effect operation, per device command kind, per device op). */
#define NTEL_NAMES(X) \
  X(NT_NONE, "none") \
  X(NT_DISPATCH, "exec.dispatch") X(NT_TAKE, "exec.take_results") X(NT_WINSTEP, "exec.window_step") \
  X(NT_DELIVER, "exec.deliver") X(NT_SUBMIT, "exec.submit_batch") X(NT_SUBMIT_PREP, "exec.submit_prepare") \
  X(NT_FXCALL, "lean.fx_call") X(NT_FXCALLH, "lean.fx_call_heap") X(NT_DVCALL, "lean.device_entry") \
  X(NT_DVFILES, "dev.files") X(NT_DVREAD, "dev.read_file") X(NT_MARSH_IN, "glue.bytes_to_array") \
  X(NT_MARSH_OUT, "glue.array_to_bytes") X(NT_MARSH_PLAN, "glue.plan_words") X(NT_DVSEND, "glue.reply") \
  X(NT_MACHINE, "machine.exec") X(NT_VKSUBMIT, "machine.queue_submit") X(NT_VKFENCE, "machine.fence_wait") \
  X(NT_STAGE, "machine.staging_copy") X(NT_READAT, "machine.file_read") X(NT_READBACK, "machine.readback") \
  X(NT_GCCOLL, "gc.collect") X(NT_GCMARK, "gc.mark") X(NT_GCSWEEP, "gc.sweep") \
  X(NT_WINPUMP, "win.pump") X(NT_WININPUT, "win.input") X(NT_FILEOP, "file.op") \
  X(NT_C_GCLIVE, "gc.live_kib") X(NT_C_GCALLOC, "gc.allocated_kib") X(NT_C_GCFOOT, "gc.footprint_kib") \
  X(NT_C_GCN, "gc.collections") X(NT_C_QUEUE, "exec.queue_events") X(NT_C_PLANW, "glue.plan_words") \
  X(NT_C_STAGEB, "machine.staging_kib") X(NT_DRAIN, "tel.drain") X(NT_C_DROPS, "tel.dropped") \
  X(NT_C_FILEKIB, "tel.file_kib") X(NT_C_WINDOWS, "machine.windows") X(NT_C_STALL, "tel.sampler_stall_ticks_x4096") \
  X(NT_PINIT, "prog.init") X(NT_PSTEP, "prog.step") X(NT_WDISP, "work.dispatch") X(NT_C_HEAPKIB, "heap.live_kib") \
  X(NT_FILEMAP, "file.map") X(NT_FILEMREAD, "file.mapped_read") X(NT_C_PFKIB, "file.prefetch_kib") \
  X(NT_C_MAPKIB, "file.mapped_kib") \
  X(NT_FIXED_END, "")
enum {
#define X(sym, str) sym,
  NTEL_NAMES(X)
#undef X
};
/* ranges: the family number, the effect operation, the device command kind, the device operation code */
enum { NT_FAM = 64, NT_OP = 96, NT_KIND = 256, NT_DVOP = 320, NT_END = 448 };

#define NTEL_RINGS 3
#define NTEL_MAIN_CAP (1u << 18)   /* 4 MiB */
#define NTEL_SAMP_CAP (1u << 15)   /* 512 KiB */
#define NTEL_TEL_CAP (1u << 12)

typedef struct { uint64_t t; uint16_t name; uint8_t kind; uint8_t ring; uint32_t arg; } ntel_ev;

typedef struct {
  _Alignas(64) uint64_t head;      /* the producer's cursor (released after the event is stored) */
  uint64_t tail_seen;              /* the producer's last read of `tail` */
  uint64_t dropped;                /* the producer's count of events that found no room */
  ntel_ev *buf;
  uint64_t mask;
  uint32_t os_tid;
  _Alignas(64) uint64_t tail;      /* the drain's cursor (released after the events are written) */
} ntel_ring;

static ntel_ring ntel_rings[NTEL_RINGS];
volatile uint8_t ntel_on;          /* the one flag the program thread tests at every span edge */
static uint32_t ntel_main_tid;
static char ntel_path[1024];       /* set by the switch, read when telemetry starts */
static uint32_t ntel_hz = 1000;
static int ntel_started, ntel_booted;
static volatile int ntel_stop_flag, ntel_final;
static HANDLE ntel_stop_ev, ntel_drain_th, ntel_samp_th, ntel_main_h;
static FILE *ntel_file;
static uint64_t ntel_written, ntel_samples, ntel_filebytes;
static uint64_t ntel_image_base, ntel_image_size;
static uint64_t ntel_code_lo[8], ntel_code_hi[8];
static int ntel_ncode;
static uint64_t ntel_stack_top, ntel_stack_low;
static uint64_t ntel_stall_ticks;   /* the sampler's: time the program thread stood suspended, upper bound (TSC ticks) */

static FILE *nfx_fopen(int kind, const wchar_t *path, const wchar_t *mode);

static inline uint64_t ntel_tsc(void) { return __builtin_ia32_rdtsc(); }

static inline void ntel_put(ntel_ring *r, uint8_t ring, uint8_t kind, uint16_t name, uint32_t arg, uint64_t t) {
  uint64_t h = r->head;
  ntel_ev *e;
  if (h - r->tail_seen > r->mask) {
    r->tail_seen = __atomic_load_n(&r->tail, __ATOMIC_ACQUIRE);
    if (h - r->tail_seen > r->mask) { r->dropped += 1; return; }
  }
  e = &r->buf[h & r->mask];
  e->t = t; e->name = name; e->kind = kind; e->ring = ring; e->arg = arg;
  __atomic_store_n(&r->head, h + 1, __ATOMIC_RELEASE);
}

/* the program thread's edge: the thread test keeps another thread of the process out of the single-producer ring */
static __attribute__((noinline)) void ntel_main_ev(uint8_t kind, uint16_t name, uint32_t arg) {
  if (GetCurrentThreadId() != ntel_main_tid) return;
  ntel_put(&ntel_rings[0], 0, kind, name, arg, ntel_tsc());
}

#define NTEL_BEGIN(n) do { if (__builtin_expect(ntel_on, 0)) ntel_main_ev(NTEL_BEGIN_K, (uint16_t)(n), 0); } while (0)
#define NTEL_END(n) do { if (__builtin_expect(ntel_on, 0)) ntel_main_ev(NTEL_END_K, (uint16_t)(n), 0); } while (0)
#define NTEL_END_ARG(n, a) do { if (__builtin_expect(ntel_on, 0)) ntel_main_ev(NTEL_END_K, (uint16_t)(n), (uint32_t)(a)); } while (0)
#define NTEL_BEGIN_ARG(n, a) do { if (__builtin_expect(ntel_on, 0)) ntel_main_ev(NTEL_BEGIN_K, (uint16_t)(n), (uint32_t)(a)); } while (0)
#define NTEL_COUNT(n, v) do { if (__builtin_expect(ntel_on, 0)) ntel_main_ev(NTEL_COUNT_K, (uint16_t)(n), ntel_sat((uint64_t)(v))); } while (0)
#define NTEL_ENABLED() (ntel_on != 0)

static inline uint32_t ntel_sat(uint64_t v) { return v > 0xFFFFFFFFu ? 0xFFFFFFFFu : (uint32_t)v; }

/* ---- file reads (kinds 13 to 15): every ranged read the program thread asks for, as three small events ----
 * READ  (13): t = TSC, arg = length (saturated)
 * READX (14): t = byte offset, arg = the file's key (FNV-1a of its path, or a fixed key); always right after its READ
 * PATH  (15): the first time a key is seen: name = chunk number, arg = key, t = 8 characters of the path (low bytes),
 *             zero padded; the report joins the chunks.
 * Nothing is formatted or allocated: the key is a hash computed in place, the first sight of a key costs up to 32 more events. */
static uint32_t ntel_seen_keys[1024];
static __attribute__((noinline)) void ntel_read_ev(uint32_t key, const wchar_t *w, const char *a, uint64_t offset, uint64_t length) {
  uint32_t slot, c, n = 0;
  if (GetCurrentThreadId() != ntel_main_tid) return;
  if (key == 0) key = 1;
  slot = key & 1023u;
  for (c = 0; c < 1024u && ntel_seen_keys[slot] != 0 && ntel_seen_keys[slot] != key; c += 1) slot = (slot + 1) & 1023u;
  if (c < 1024u && ntel_seen_keys[slot] == 0) {
    ntel_seen_keys[slot] = key;
    for (c = 0; c < 32u; c += 1) {
      uint64_t chunk = 0;
      uint32_t j, z = 0;
      for (j = 0; j < 8u; j += 1) {
        uint32_t ch = w != NULL ? (uint32_t)w[n] : a != NULL ? (uint32_t)(unsigned char)a[n] : 0;
        if (ch == 0) { z = 1; break; }
        chunk |= (uint64_t)(ch & 0xFFu) << (8 * j);
        n += 1;
      }
      ntel_put(&ntel_rings[0], 0, NTEL_PATH_K, (uint16_t)c, key, chunk);
      if (z) break;
    }
  }
  ntel_put(&ntel_rings[0], 0, NTEL_READ_K, 0, ntel_sat(length), ntel_tsc());
  ntel_put(&ntel_rings[0], 0, NTEL_READX_K, 0, key, offset);
}
static inline uint32_t ntel_hash_w(const wchar_t *w) {
  uint32_t h = 2166136261u;
  while (*w) { h = (h ^ (uint32_t)(*w & 0xFFFF)) * 16777619u; w += 1; }
  return h;
}
#define NTEL_READ_W(path, off, len) do { if (__builtin_expect(ntel_on, 0)) ntel_read_ev(ntel_hash_w(path), (path), NULL, (off), (len)); } while (0)
#define NTEL_READ_KEY(key, label, off, len) do { if (__builtin_expect(ntel_on, 0)) ntel_read_ev((key), NULL, (label), (off), (len)); } while (0)

/* ---- the telemetry thread: drains every ring into the file ---- */

static void ntel_write(const void *p, size_t n) {
  if (n == 0) return;
  fwrite(p, 1, n, ntel_file);
  ntel_filebytes += n;
}

static void ntel_rec(uint8_t kind, uint16_t name, uint8_t ring, uint32_t arg, uint64_t t) {
  ntel_ev e;
  e.t = t; e.name = name; e.kind = kind; e.ring = ring; e.arg = arg;
  ntel_write(&e, sizeof e);
  ntel_written += 1;
}

static void ntel_name_rec(uint16_t id, const char *s) {
  size_t n = strlen(s), k;
  uint8_t raw[16];
  ntel_rec(NTEL_NAME_K, id, 0, (uint32_t)n, 0);
  for (k = 0; k < n; k += 16) {
    memset(raw, 0, sizeof raw);
    memcpy(raw, s + k, n - k < 16 ? n - k : 16);
    ntel_write(raw, 16);
  }
}

static uint64_t ntel_clk_tsc[2], ntel_clk_ns[2]; /* the first and the last reading */
static void ntel_clock_pair(void) {
  LARGE_INTEGER f, a, b;
  uint64_t tsc, ns;
  QueryPerformanceFrequency(&f);
  QueryPerformanceCounter(&a);
  tsc = ntel_tsc();
  QueryPerformanceCounter(&b);
  {
    uint64_t q = ((uint64_t)a.QuadPart + (uint64_t)b.QuadPart) / 2u, fq = (uint64_t)f.QuadPart;
    ns = q / fq * 1000000000ull + q % fq * 1000000000ull / fq;
  }
  if (ntel_clk_tsc[0] == 0) { ntel_clk_tsc[0] = tsc; ntel_clk_ns[0] = ns; }
  ntel_clk_tsc[1] = tsc; ntel_clk_ns[1] = ns;
  ntel_rec(NTEL_CLKA_K, 0, 0, 0, tsc);
  ntel_rec(NTEL_CLKB_K, 0, 0, 0, ns);
}

/* One pass over the rings; returns the records moved. */
static uint64_t ntel_now_ms(void) {
  LARGE_INTEGER f, c;
  QueryPerformanceFrequency(&f);
  QueryPerformanceCounter(&c);
  return (uint64_t)c.QuadPart / (uint64_t)f.QuadPart * 1000u + (uint64_t)c.QuadPart % (uint64_t)f.QuadPart * 1000u / (uint64_t)f.QuadPart;
}

static uint64_t ntel_drain_once(void) {
  uint64_t moved = 0;
  int i;
  for (i = 0; i < NTEL_RINGS; i += 1) {
    ntel_ring *r = &ntel_rings[i];
    uint64_t h, t, n, first;
    if (r->buf == NULL) continue;
    h = __atomic_load_n(&r->head, __ATOMIC_ACQUIRE);
    t = r->tail;
    n = h - t;
    if (n == 0) continue;
    first = r->mask + 1 - (t & r->mask);
    if (first > n) first = n;
    ntel_write(&r->buf[t & r->mask], (size_t)(first * sizeof(ntel_ev)));
    if (n > first) ntel_write(&r->buf[0], (size_t)((n - first) * sizeof(ntel_ev)));
    __atomic_store_n(&r->tail, h, __ATOMIC_RELEASE);
    moved += n;
  }
  ntel_written += moved;
  return moved;
}

static void ntel_header(void) {
  uint8_t raw[16];
  uint32_t i, v;
  memset(raw, 0, sizeof raw);
  memcpy(raw, "NMATEL01", 8);
  v = 0;
  memcpy(raw + 8, &v, 4);
  v = 1;
  memcpy(raw + 12, &v, 4);
  ntel_write(raw, 16);
  ntel_rec(NTEL_IMAGE_K, 0, 0, (uint32_t)ntel_image_base, ntel_image_size);
  ntel_rec(NTEL_IMAGE_K, 1, 0, 0, ntel_image_base);
#define X(sym, str) if (sym != NT_NONE && sym != NT_FIXED_END) ntel_name_rec((uint16_t)sym, str);
  NTEL_NAMES(X)
#undef X
  for (i = 0; i < 32; i += 1) { char s[32]; snprintf(s, sizeof s, "exec.family.%u", i); ntel_name_rec((uint16_t)(NT_FAM + i), s); }
  for (i = 0; i < 128; i += 1) { char s[32]; snprintf(s, sizeof s, "exec.request.op%u", i); ntel_name_rec((uint16_t)(NT_OP + i), s); }
  for (i = 0; i < 64; i += 1) { char s[32]; snprintf(s, sizeof s, "dev.command.kind%u", i); ntel_name_rec((uint16_t)(NT_KIND + i), s); }
  for (i = 0; i < 128; i += 1) { char s[32]; snprintf(s, sizeof s, "machine.op%u", i); ntel_name_rec((uint16_t)(NT_DVOP + i), s); }
  ntel_clock_pair();
}

static const char *const ntel_ring_names[NTEL_RINGS] = { "program", "sampler", "telemetry" };

static void ntel_ring_defs(void) {
  int i;
  for (i = 0; i < NTEL_RINGS; i += 1) {
    ntel_rec(NTEL_RING_K, 0, (uint8_t)i, ntel_rings[i].os_tid, 0);
    ntel_name_rec(0xFFFFu, ntel_ring_names[i]);
  }
}

static DWORD WINAPI ntel_drain_main(LPVOID unused) {
  uint64_t last_clock = ntel_now_ms(), last_flush = last_clock;
  (void)unused;
  ntel_rings[2].os_tid = GetCurrentThreadId();
  ntel_header();
  fflush(ntel_file);
  for (;;) {
    int stop = ntel_final;
    uint64_t t0 = ntel_tsc(), moved = ntel_drain_once(), t1;
    if (moved > 0 || !stop) {
      t1 = ntel_tsc();
      if (moved > 0) {
        ntel_put(&ntel_rings[2], 2, NTEL_BEGIN_K, NT_DRAIN, 0, t0);
        ntel_put(&ntel_rings[2], 2, NTEL_END_K, NT_DRAIN, ntel_sat(moved), t1);
        ntel_put(&ntel_rings[2], 2, NTEL_COUNT_K, NT_C_FILEKIB, ntel_sat(ntel_filebytes / 1024), t1);
      }
    }
    { uint64_t now = ntel_now_ms();
      if (now - last_clock > 200) { ntel_clock_pair(); last_clock = now; }
      if (now - last_flush > 250) { fflush(ntel_file); last_flush = now; } }
    if (stop) {
      if (ntel_drain_once() == 0) break;
      continue;
    }
    WaitForSingleObject(ntel_stop_ev, 5);
  }
  {
    int i;
    ntel_clock_pair();
    ntel_ring_defs();
    for (i = 0; i < NTEL_RINGS; i += 1) if (ntel_rings[i].dropped != 0) ntel_rec(NTEL_DROP_K, 0, (uint8_t)i, ntel_sat(ntel_rings[i].dropped), 0);
    ntel_rec(NTEL_STOP_K, 0, 0, ntel_sat(ntel_written + 1), 0);
  }
  fflush(ntel_file);
  return 0;
}

/* ---- the sampler: suspend the program thread, read its context and the words above its stack pointer, resume ---- */

/* A return address: the byte before it ends a call instruction (E8 rel32, FF /2, or FF 15 rel32). */
static int ntel_is_return(uint64_t a) {
  const uint8_t *p = (const uint8_t *)(uintptr_t)a;
  return p[-5] == 0xE8 || (p[-6] == 0xFF && (p[-5] == 0x15 || (p[-5] & 0xF8) == 0x90)) ||
         (p[-2] == 0xFF && ((p[-1] & 0xF8) == 0xD0 || (p[-1] & 0xF8) == 0x10)) || (p[-3] == 0xFF && (p[-2] & 0xF8) == 0x50);
}

static int ntel_in_code(uint64_t a) {
  int i;
  for (i = 0; i < ntel_ncode; i += 1) if (a >= ntel_code_lo[i] + 8 && a < ntel_code_hi[i]) return 1;
  return 0;
}

static DWORD WINAPI ntel_sampler_main(LPVOID unused) {
  CONTEXT ctx __attribute__((aligned(16)));
  uint64_t words[512];
  HANDLE timer = CreateWaitableTimerExW(NULL, NULL, 0x2 /* CREATE_WAITABLE_TIMER_HIGH_RESOLUTION */, 0x1F0003 /* TIMER_ALL_ACCESS */);
  uint32_t period_us = ntel_hz == 0 ? 1000u : 1000000u / ntel_hz;
  (void)unused;
  ntel_rings[1].os_tid = GetCurrentThreadId();
  while (!ntel_stop_flag) {
    uint64_t t, t_susp, rip, rsp, nw = 0, k;
    if (timer != NULL) {
      LARGE_INTEGER due;
      due.QuadPart = -(long long)period_us * 10;
      SetWaitableTimer(timer, &due, 0, NULL, NULL, FALSE);
      WaitForSingleObject(timer, 100);
    } else {
      WaitForSingleObject(ntel_stop_ev, period_us < 1000u ? 1u : period_us / 1000u);
    }
    if (ntel_stop_flag) break;
    t = ntel_tsc();
    if (SuspendThread(ntel_main_h) == 0xFFFFFFFFu) continue;
    t_susp = ntel_tsc();
    ctx.ContextFlags = 0x100001; /* CONTEXT_CONTROL */
    if (GetThreadContext(ntel_main_h, &ctx) == 0) { ResumeThread(ntel_main_h); continue; }
    rip = ctx.Rip;
    rsp = ctx.Rsp;
    /* nothing that can take a lock runs while the thread is suspended: a bounded copy of its stack words */
    if (rsp >= ntel_stack_low && rsp < ntel_stack_top) {
      nw = (ntel_stack_top - rsp) / 8;
      if (nw > 512) nw = 512;
      for (k = 0; k < nw; k += 1) words[k] = ((const uint64_t *)(uintptr_t)rsp)[k];
    }
    ResumeThread(ntel_main_h);
    ntel_stall_ticks += ntel_tsc() - t_susp;
    {
      uint16_t frames[1];
      uint64_t cand[8];
      uint32_t nf = 0;
      (void)frames;
      for (k = 0; k < nw && nf < 8; k += 1)
        if (ntel_in_code(words[k]) && ntel_is_return(words[k])) cand[nf++] = words[k];
      {
        ntel_ring *r = &ntel_rings[1];
        uint64_t h = r->head;
        if (h + 1 + nf - __atomic_load_n(&r->tail, __ATOMIC_ACQUIRE) > r->mask + 1) { r->dropped += 1; continue; }
        {
          ntel_ev *e = &r->buf[h & r->mask];
          e->t = t; e->name = (uint16_t)nf; e->kind = NTEL_SAMPLE_K; e->ring = 1;
          e->arg = (rip >= ntel_image_base && rip < ntel_image_base + ntel_image_size) ? (uint32_t)(rip - ntel_image_base) : 0xFFFFFFFFu;
        }
        for (k = 0; k < nf; k += 1) {
          ntel_ev *e = &r->buf[(h + 1 + k) & r->mask];
          e->t = 0; e->name = 0; e->kind = NTEL_FRAME_K; e->ring = 1; e->arg = (uint32_t)(cand[k] - ntel_image_base);
        }
        __atomic_store_n(&r->head, h + 1 + nf, __ATOMIC_RELEASE);
        ntel_samples += 1;
        if ((ntel_samples & 255u) == 0) ntel_put(&ntel_rings[1], 1, NTEL_COUNT_K, NT_C_STALL, ntel_sat(ntel_stall_ticks >> 12), ntel_tsc());
      }
    }
  }
  ntel_put(&ntel_rings[1], 1, NTEL_COUNT_K, NT_C_STALL, ntel_sat(ntel_stall_ticks >> 12), ntel_tsc());
  if (timer != NULL) CloseHandle(timer);
  return 0;
}

/* ---- start and stop ---- */

static void ntel_image(void) {
  const uint8_t *base = (const uint8_t *)GetModuleHandleW(NULL);
  uint32_t pe, nsec, optsz, i;
  const uint8_t *sec;
  ntel_image_base = (uint64_t)(uintptr_t)base;
  memcpy(&pe, base + 0x3c, 4);
  nsec = *(const uint16_t *)(base + pe + 6);
  optsz = *(const uint16_t *)(base + pe + 20);
  ntel_image_size = *(const uint32_t *)(base + pe + 24 + 56);
  sec = base + pe + 24 + optsz;
  ntel_ncode = 0;
  for (i = 0; i < nsec && ntel_ncode < 8; i += 1, sec += 40) {
    uint32_t vsize = *(const uint32_t *)(sec + 8), va = *(const uint32_t *)(sec + 12), flags = *(const uint32_t *)(sec + 36);
    if (flags & 0x20u) { ntel_code_lo[ntel_ncode] = ntel_image_base + va; ntel_code_hi[ntel_ncode] = ntel_image_base + va + vsize; ntel_ncode += 1; }
  }
}

static void ntel_stop(void) {
  if (!ntel_started) return;
  ntel_started = 0;
  ntel_on = 0;
  ntel_stop_flag = 1;
  SetEvent(ntel_stop_ev);
  if (ntel_samp_th != NULL) WaitForSingleObject(ntel_samp_th, 2000);
  ntel_final = 1;
  SetEvent(ntel_stop_ev);
  if (ntel_drain_th != NULL) WaitForSingleObject(ntel_drain_th, 10000);
  if (ntel_file != NULL) { fclose(ntel_file); ntel_file = NULL; }
}

/* The cost of one span edge on this machine, in nanoseconds: 200000 edges into a scratch ring, timed with the clock the
 * trace uses.  For the overhead report; nothing is recorded. */
static double ntel_edge_cost_ns(void) {
  static ntel_ev scratch[1u << 12];
  ntel_ring r;
  LARGE_INTEGER f, a, b;
  uint64_t t0, t1, i;
  memset(&r, 0, sizeof r);
  r.buf = scratch; r.mask = (1u << 12) - 1;
  QueryPerformanceFrequency(&f);
  QueryPerformanceCounter(&a);
  t0 = ntel_tsc();
  for (i = 0; i < 200000; i += 1) {
    ntel_put(&r, 0, NTEL_BEGIN_K, NT_GCMARK, 0, ntel_tsc());
    r.tail = r.head; /* a drain that keeps up */
  }
  t1 = ntel_tsc();
  QueryPerformanceCounter(&b);
  (void)t0; (void)t1;
  return (double)(b.QuadPart - a.QuadPart) * 1.0e9 / (double)f.QuadPart / 200000.0;
}

/* The time the sampler held the program thread suspended, in milliseconds (an upper bound: from before SuspendThread
 * to after ResumeThread), by the clock readings of the trace. */
static double ntel_stat_stall_ms(void) {
  if (ntel_clk_tsc[1] <= ntel_clk_tsc[0]) return 0;
  return (double)ntel_stall_ticks * (double)(ntel_clk_ns[1] - ntel_clk_ns[0]) / (double)(ntel_clk_tsc[1] - ntel_clk_tsc[0]) / 1.0e6;
}

/* The counts a short summary line wants. */
static uint64_t ntel_stat_events(void) { return ntel_written; }
static uint64_t ntel_stat_dropped(void) { return ntel_rings[0].dropped + ntel_rings[1].dropped + ntel_rings[2].dropped; }
static uint64_t ntel_stat_samples(void) { return ntel_samples; }

/* Starts telemetry on the calling thread (the program thread).  0 when it could not (the reason on stderr). */
static int ntel_start(const char *path, uint32_t hz) {
  wchar_t wide[1024];
  int n;
  if (ntel_started) return 1;
  n = MultiByteToWideChar(CP_UTF8, 0, path, -1, wide, 1024);
  if (n <= 0) { fprintf(stderr, "noema runtime: --telemetry %s: not a valid path\n", path); return 0; }
  ntel_file = nfx_fopen(25, wide, L"wb");
  if (ntel_file == NULL) {
    fprintf(stderr, "noema runtime: --telemetry %s: the file is not under an --allow-write directory, or cannot be created; telemetry is off\n", path);
    return 0;
  }
  if (hz != 0) ntel_hz = hz;
  ntel_rings[0].buf = (ntel_ev *)calloc(NTEL_MAIN_CAP, sizeof(ntel_ev)); ntel_rings[0].mask = NTEL_MAIN_CAP - 1;
  ntel_rings[1].buf = (ntel_ev *)calloc(NTEL_SAMP_CAP, sizeof(ntel_ev)); ntel_rings[1].mask = NTEL_SAMP_CAP - 1;
  ntel_rings[2].buf = (ntel_ev *)calloc(NTEL_TEL_CAP, sizeof(ntel_ev)); ntel_rings[2].mask = NTEL_TEL_CAP - 1;
  if (ntel_rings[0].buf == NULL || ntel_rings[1].buf == NULL || ntel_rings[2].buf == NULL) {
    fprintf(stderr, "noema runtime: --telemetry: out of memory; telemetry is off\n");
    fclose(ntel_file); ntel_file = NULL;
    return 0;
  }
  ntel_main_tid = GetCurrentThreadId();
  ntel_rings[0].os_tid = ntel_main_tid;
  ntel_stack_top = (uint64_t)__readgsqword(8);
  ntel_stack_low = (uint64_t)__readgsqword(16);
  ntel_image();
  ntel_stop_ev = CreateEventW(NULL, TRUE, FALSE, NULL);
  DuplicateHandle(GetCurrentProcess(), GetCurrentThread(), GetCurrentProcess(), &ntel_main_h, 0, FALSE, 2 /* DUPLICATE_SAME_ACCESS */);
  ntel_stop_flag = 0;
  ntel_final = 0;
  ntel_drain_th = CreateThread(NULL, 0, ntel_drain_main, NULL, 0, NULL);
  if (ntel_drain_th == NULL || ntel_main_h == NULL || ntel_stop_ev == NULL) {
    fprintf(stderr, "noema runtime: --telemetry: cannot start the telemetry thread; telemetry is off\n");
    return 0;
  }
  if (ntel_hz > 0) ntel_samp_th = CreateThread(NULL, 0, ntel_sampler_main, NULL, 0, NULL);
  ntel_started = 1;
  ntel_on = 1;
  atexit(ntel_stop);
  return 1;
}

/* The switches' side (`nrt_take_switches`): remember the file and rate; nothing starts until the program thread
 * reaches an entry point of the executor (`ntel_boot`), when the grants are in place. */
static void ntel_set_path(const char *p) { snprintf(ntel_path, sizeof ntel_path, "%s", p); }
static void ntel_set_hz(uint32_t hz) { ntel_hz = hz; }
/* what `render.poses` looks for in an executable before it asks for telemetry (WG-6472) */
static const char ntel_marker[] __attribute__((used)) = "NMATEL01-telemetry-built-in";
int nrt_grants_ready(void); /* noema_rt.c: the prologue has admitted the run's --allow-* switches */
static void ntel_boot(void) {
  if (!nrt_grants_ready()) return; /* the file is opened through the gate: not before the grants are in place */
  ntel_booted = 1;
  if (ntel_path[0] != 0) ntel_start(ntel_path, 0);
}
#define NTEL_BOOT() do { if (__builtin_expect(!ntel_booted, 0)) ntel_boot(); } while (0)

#endif /* NOEMA_TEL */
#endif /* NOEMA_TEL_C */
