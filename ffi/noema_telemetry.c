/*
 * Noema telemetry runtime (WG-6265).  Off by default; enabled by `--telemetry[=PATH]` (see
 * NoemaShell/Telemetry.lean and docs/telemetry.md).
 *
 * Hot path, telemetry off: one read of `g_on` (noema_tel_enabled), done by the Lean caller.
 * Hot path, telemetry on: a monotonic timestamp, a name-id lookup (a short critical section over an
 * append-only table), and one fixed-size record stored into this thread's ring buffer.  The owner
 * thread never waits and never does I/O.  A full ring drops the record and counts the drop.
 *
 * A background thread drains the rings, in order, into a JSON Lines file.  At stop (and at process
 * exit, through atexit) it drains what is left and writes one `drop` record per ring that dropped.
 *
 * Span ids are (ring number << 40) | sequence, so they are unique across threads and stay below 2^53.
 * Only the Windows build records anything; other platforms compile to a no-op.
 */
#include <lean/lean.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>
#include <process.h>
#endif

#define TEL_RING_CAP (1u << 16)   /* records per thread ring (48 bytes each) */
#define TEL_MAX_RINGS 256
#define TEL_MAX_NAMES 4096
#define TEL_NAME_SLOTS 8192       /* power of two, twice the name capacity */
#define TEL_STACK 256

enum { TEL_BEGIN = 1, TEL_END = 2, TEL_COUNT = 3 };

typedef struct {
  uint64_t id;      /* begin/end: span id */
  uint64_t parent;  /* begin: parent span id (0 = root) */
  uint64_t t;       /* ns since start */
  uint64_t value;   /* count: the amount */
  uint32_t name;    /* begin/count: name id */
  uint32_t tid;     /* OS thread id */
  uint32_t kind;
  uint32_t pad;
} tel_rec;

typedef struct {
  tel_rec *buf;      /* NULL for the dead ring (no slot left): every record is counted as dropped */
  uint64_t head;     /* producer (owner thread) writes, release; drain reads, acquire */
  uint64_t tail;     /* drain thread writes, release */
  uint64_t dropped;  /* atomic: records the owner could not store */
  uint64_t seq;      /* owner only */
  uint32_t idx;      /* 1-based ring number, part of every span id */
  uint32_t tid;      /* OS thread id of the owner */
} tel_ring;

static tel_ring g_dead_ring;
static __thread tel_ring *t_ring = NULL;
static __thread uint64_t t_stack[TEL_STACK];
static __thread uint32_t t_depth = 0;

static uint8_t g_on = 0;            /* the one flag read on the hot path */
static uint8_t g_state = 0;         /* 0 idle, 1 running, 2 stopped (never restarted) */
static volatile uint8_t g_stop = 0; /* asks the drain thread to finish */
static uint64_t g_overflow = 0;     /* drops for threads that found no ring slot (atomic) */

static tel_ring *g_rings[TEL_MAX_RINGS];
static uint32_t g_nrings = 0;       /* release-stored after g_rings[i] is set */

static char *g_names[TEL_MAX_NAMES];
static size_t g_name_len[TEL_MAX_NAMES];
static uint32_t g_slot[TEL_NAME_SLOTS];  /* 0 = empty; else a name id */
static uint32_t g_nnames = 1;

#ifdef _WIN32
static CRITICAL_SECTION g_lock;
static LARGE_INTEGER g_q0, g_freq;
static FILE *g_file = NULL;
static HANDLE g_thread = NULL;

static uint64_t now_ns(void) {
  LARGE_INTEGER q;
  QueryPerformanceCounter(&q);
  uint64_t d = (uint64_t)(q.QuadPart - g_q0.QuadPart);
  uint64_t f = (uint64_t)g_freq.QuadPart;
  return (d / f) * 1000000000ULL + ((d % f) * 1000000000ULL) / f;
}

/* Id of a name, interning it on first use.  Id 0 is "<overflow>" (table full). */
static uint32_t name_intern(b_lean_obj_arg s) {
  const char *p = lean_string_cstr(s);
  size_t n = lean_string_size(s) - 1;
  uint64_t h = 1469598103934665603ULL;
  for (size_t i = 0; i < n; i++) { h ^= (unsigned char)p[i]; h *= 1099511628211ULL; }
  uint32_t id = 0;
  EnterCriticalSection(&g_lock);
  uint32_t slot = (uint32_t)(h & (TEL_NAME_SLOTS - 1));
  for (;;) {
    uint32_t cur = g_slot[slot];
    if (cur == 0) break;
    if (g_name_len[cur] == n && memcmp(g_names[cur], p, n) == 0) { id = cur; break; }
    slot = (slot + 1) & (TEL_NAME_SLOTS - 1);
  }
  if (id == 0 && g_nnames < TEL_MAX_NAMES) {
    char *c = (char *)malloc(n + 1);
    if (c) {
      memcpy(c, p, n); c[n] = 0;
      id = g_nnames++;
      g_names[id] = c; g_name_len[id] = n; g_slot[slot] = id;
    }
  }
  LeaveCriticalSection(&g_lock);
  return id;
}

/* The calling thread's ring; allocated on its first record.  Never NULL. */
static tel_ring *ring_get(void) {
  if (t_ring) return t_ring;
  tel_ring *r = (tel_ring *)calloc(1, sizeof *r);
  if (!r) { t_ring = &g_dead_ring; return t_ring; }
  r->buf = (tel_rec *)malloc(sizeof(tel_rec) * TEL_RING_CAP);
  r->tid = (uint32_t)GetCurrentThreadId();
  EnterCriticalSection(&g_lock);
  if (!r->buf || g_nrings >= TEL_MAX_RINGS) {
    LeaveCriticalSection(&g_lock);
    free(r->buf); free(r);
    t_ring = &g_dead_ring;
    return t_ring;
  }
  r->idx = g_nrings + 1;
  g_rings[g_nrings] = r;
  __atomic_store_n(&g_nrings, g_nrings + 1, __ATOMIC_RELEASE);
  LeaveCriticalSection(&g_lock);
  t_ring = r;
  return r;
}

static inline void emit(tel_ring *r, uint32_t kind, uint32_t name, uint64_t id, uint64_t parent, uint64_t value) {
  if (!r->buf) { __atomic_fetch_add(&g_overflow, 1, __ATOMIC_RELAXED); return; }
  uint64_t h = r->head;
  uint64_t t = __atomic_load_n(&r->tail, __ATOMIC_ACQUIRE);
  if (h - t >= TEL_RING_CAP) { __atomic_fetch_add(&r->dropped, 1, __ATOMIC_RELAXED); return; }
  tel_rec *x = &r->buf[h & (TEL_RING_CAP - 1)];
  x->id = id; x->parent = parent; x->value = value;
  x->name = name; x->tid = r->tid; x->kind = kind; x->pad = 0;
  x->t = now_ns();
  __atomic_store_n(&r->head, h + 1, __ATOMIC_RELEASE);
}

/* ---- drain thread ---- */

/* Output is formatted into a buffer by the drain thread and written in large blocks. */
#define OBUF_CAP (1u << 16)
static char g_obuf[OBUF_CAP];
static size_t g_olen = 0;

static void ob_flush(void) {
  if (g_olen) { fwrite(g_obuf, 1, g_olen, g_file); g_olen = 0; }
}
static void ob_put(const char *s, size_t n) {
  if (g_olen + n > OBUF_CAP) ob_flush();
  if (n > OBUF_CAP) { fwrite(s, 1, n, g_file); return; }
  memcpy(g_obuf + g_olen, s, n);
  g_olen += n;
}
static void ob_chr(char c) { if (g_olen + 1 > OBUF_CAP) ob_flush(); g_obuf[g_olen++] = c; }
static void ob_u64(uint64_t v) {
  char tmp[24]; size_t i = sizeof tmp;
  do { tmp[--i] = (char)('0' + (v % 10)); v /= 10; } while (v);
  ob_put(tmp + i, sizeof tmp - i);
}
static void ob_str(const char *s) { ob_put(s, strlen(s)); }

static void write_json_str(const char *p, size_t n) {
  ob_chr('"');
  for (size_t i = 0; i < n; i++) {
    unsigned char c = (unsigned char)p[i];
    if (c == '"' || c == '\\') { ob_chr('\\'); ob_chr((char)c); }
    else if (c < 0x20) { ob_str("\\u00"); ob_chr("0123456789abcdef"[c >> 4]); ob_chr("0123456789abcdef"[c & 15]); }
    else ob_chr((char)c);
  }
  ob_chr('"');
}

static void write_rec(const tel_rec *x) {
  const char *nm = g_names[x->name] ? g_names[x->name] : "<overflow>";
  size_t nl = g_names[x->name] ? g_name_len[x->name] : 10;
  switch (x->kind) {
  case TEL_BEGIN:
    ob_str("{\"k\":\"b\",\"id\":"); ob_u64(x->id);
    ob_str(",\"p\":"); ob_u64(x->parent);
    ob_str(",\"n\":"); write_json_str(nm, nl);
    ob_str(",\"t\":"); ob_u64(x->t);
    ob_str(",\"tid\":"); ob_u64(x->tid); ob_str("}\n");
    break;
  case TEL_END:
    ob_str("{\"k\":\"e\",\"id\":"); ob_u64(x->id);
    ob_str(",\"t\":"); ob_u64(x->t);
    ob_str(",\"tid\":"); ob_u64(x->tid); ob_str("}\n");
    break;
  case TEL_COUNT:
    ob_str("{\"k\":\"c\",\"n\":"); write_json_str(nm, nl);
    ob_str(",\"v\":"); ob_u64(x->value);
    ob_str(",\"t\":"); ob_u64(x->t);
    ob_str(",\"tid\":"); ob_u64(x->tid); ob_str("}\n");
    break;
  default: break;
  }
}

/* Writes every record published so far; returns how many. */
static size_t drain_pass(void) {
  size_t total = 0;
  uint32_t n = __atomic_load_n(&g_nrings, __ATOMIC_ACQUIRE);
  for (uint32_t i = 0; i < n; i++) {
    tel_ring *r = g_rings[i];
    uint64_t t = r->tail;
    uint64_t h = __atomic_load_n(&r->head, __ATOMIC_ACQUIRE);
    while (t != h) {
      write_rec(&r->buf[t & (TEL_RING_CAP - 1)]);
      t++; total++;
    }
    __atomic_store_n(&r->tail, t, __ATOMIC_RELEASE);
  }
  ob_flush();
  return total;
}

static void write_drops(void) {
  uint32_t n = __atomic_load_n(&g_nrings, __ATOMIC_ACQUIRE);
  for (uint32_t i = 0; i < n; i++) {
    tel_ring *r = g_rings[i];
    uint64_t d = __atomic_load_n(&r->dropped, __ATOMIC_RELAXED);
    if (d) fprintf(g_file, "{\"k\":\"drop\",\"tid\":%u,\"n\":%llu}\n", r->tid, (unsigned long long)d);
  }
  uint64_t o = __atomic_load_n(&g_overflow, __ATOMIC_RELAXED);
  if (o) fprintf(g_file, "{\"k\":\"drop\",\"tid\":0,\"n\":%llu}\n", (unsigned long long)o);
}

static DWORD WINAPI drain_main(LPVOID arg) {
  (void)arg;
  for (;;) {
    int stop = __atomic_load_n(&g_stop, __ATOMIC_ACQUIRE);
    size_t n = drain_pass();
    if (stop && n == 0) break;
    Sleep(n ? 1 : 5);
  }
  write_drops();
  fflush(g_file);
  return 0;
}

static void stop_impl(void) {
  if (g_state != 1) return;
  __atomic_store_n(&g_on, 0, __ATOMIC_RELEASE);
  __atomic_store_n(&g_stop, 1, __ATOMIC_RELEASE);
  WaitForSingleObject(g_thread, INFINITE);
  CloseHandle(g_thread);
  g_thread = NULL;
  fclose(g_file);
  g_file = NULL;
  g_state = 2;
}

static void stop_at_exit(void) { stop_impl(); }
#endif /* _WIN32 */

/* ---- Lean interface ---- */

/* Pure-looking flag read; the argument is the unit value. */
LEAN_EXPORT uint8_t noema_tel_enabled(lean_obj_arg u) {
  (void)u;
  return __atomic_load_n(&g_on, __ATOMIC_RELAXED);
}

/* Starts recording into PATH (JSON Lines).  Returns false if it cannot start (already started, or
   the file cannot be created). */
LEAN_EXPORT lean_obj_res noema_tel_start(b_lean_obj_arg path) {
#ifdef _WIN32
  if (g_state != 0) return lean_io_result_mk_ok(lean_box(0));
  int wn = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, lean_string_cstr(path), -1, NULL, 0);
  if (wn <= 0) return lean_io_result_mk_ok(lean_box(0));
  wchar_t *wp = (wchar_t *)malloc(sizeof(wchar_t) * (size_t)wn);
  if (!wp) return lean_io_result_mk_ok(lean_box(0));
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, lean_string_cstr(path), -1, wp, wn);
  FILE *f = _wfopen(wp, L"wb");
  free(wp);
  if (!f) return lean_io_result_mk_ok(lean_box(0));
  static char fbuf[1 << 20];
  setvbuf(f, fbuf, _IOFBF, sizeof fbuf);
  InitializeCriticalSection(&g_lock);
  QueryPerformanceFrequency(&g_freq);
  QueryPerformanceCounter(&g_q0);
  g_file = f;
  g_names[0] = (char *)"<overflow>"; g_name_len[0] = 10;
  fprintf(f, "{\"schema\":\"noema-telemetry\",\"version\":1,\"unit\":\"ns\",\"clock\":\"QueryPerformanceCounter\",\"pid\":%lu}\n",
          (unsigned long)GetCurrentProcessId());
  g_stop = 0;
  g_thread = CreateThread(NULL, 0, drain_main, NULL, 0, NULL);
  if (!g_thread) { fclose(f); g_file = NULL; return lean_io_result_mk_ok(lean_box(0)); }
  g_state = 1;
  __atomic_store_n(&g_on, 1, __ATOMIC_RELEASE);
  atexit(stop_at_exit);
  return lean_io_result_mk_ok(lean_box(1));
#else
  (void)path;
  return lean_io_result_mk_ok(lean_box(0));
#endif
}

/* Stops recording: turns the flag off, drains everything, writes the drop counts and closes the file. */
LEAN_EXPORT lean_obj_res noema_tel_stop(void) {
#ifdef _WIN32
  stop_impl();
#endif
  return lean_io_result_mk_ok(lean_box(0));
}

/* Opens a span named NAME on this thread; returns its id (0 when telemetry is off). */
LEAN_EXPORT lean_obj_res noema_tel_begin(b_lean_obj_arg name) {
  uint64_t id = 0;
#ifdef _WIN32
  if (__atomic_load_n(&g_on, __ATOMIC_RELAXED)) {
    tel_ring *r = ring_get();
    uint32_t nid = name_intern(name);
    uint32_t d = t_depth;
    uint64_t parent = d ? t_stack[(d - 1) % TEL_STACK] : 0;
    /* the dead ring (no slot for this thread) has no id space: its spans get id 0 and are counted as dropped */
    id = r->buf ? (((uint64_t)r->idx << 40) | (++r->seq)) : 0;
    t_stack[d % TEL_STACK] = id;
    t_depth = d + 1;
    emit(r, TEL_BEGIN, nid, id, parent, 0);
  }
#else
  (void)name;
#endif
  return lean_io_result_mk_ok(lean_box_uint64(id));
}

/* Closes the span with id ID opened by noema_tel_begin on this thread. */
LEAN_EXPORT lean_obj_res noema_tel_end(uint64_t id) {
#ifdef _WIN32
  if (__atomic_load_n(&g_on, __ATOMIC_RELAXED)) {
    if (t_depth) t_depth--;
    if (id && t_ring) emit(t_ring, TEL_END, 0, id, 0, 0);
  }
#else
  (void)id;
#endif
  return lean_io_result_mk_ok(lean_box(0));
}

/* Adds N to the counter NAME (a point event with an amount). */
LEAN_EXPORT lean_obj_res noema_tel_count(b_lean_obj_arg name, uint64_t n) {
#ifdef _WIN32
  if (__atomic_load_n(&g_on, __ATOMIC_RELAXED)) {
    tel_ring *r = ring_get();
    emit(r, TEL_COUNT, name_intern(name), 0, 0, n);
  }
#else
  (void)name; (void)n;
#endif
  return lean_io_result_mk_ok(lean_box(0));
}
