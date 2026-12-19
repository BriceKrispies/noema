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
 *
 * WG-6711: a trace must survive a kill (a wall or memory limit ends the process with TerminateProcess, so neither
 * the stop nor atexit runs).  The drain thread therefore flushes the file at least every TEL_FLUSH_MS, and writes the
 * process gauges (working set, private bytes, CPU) at the same period, so a killed run keeps everything up to the last
 * period and its memory and CPU figures.  Attributes (`a` records) attach a key and a string or number to the
 * innermost open span of the thread (a file path, a node count).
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
#include <psapi.h>
#endif

#define TEL_RING_CAP (1u << 16)   /* records per thread ring (48 bytes each) */
#define TEL_MAX_RINGS 256
#define TEL_MAX_NAMES 4096
#define TEL_NAME_SLOTS 8192       /* power of two, twice the name capacity */
#define TEL_STACK 256
#define TEL_FLUSH_MS 100          /* the flush and memory-sampling period: the longest a drained record waits for the file */

enum { TEL_BEGIN = 1, TEL_END = 2, TEL_COUNT = 3, TEL_ATTR_STR = 4, TEL_ATTR_NUM = 5 };

typedef struct {
  uint64_t id;      /* begin/end/attribute: span id */
  uint64_t parent;  /* begin: parent span id (0 = root) */
  uint64_t t;       /* ns since start */
  uint64_t value;   /* count: the amount; attribute: the number, or a malloc'd NUL-terminated string (owned by the record) */
  uint32_t name;    /* begin/count: name id; attribute: key id */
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
static char *g_run = NULL;          /* the run id shared by the processes of one run (`--telemetry-run=ID`) */

#ifdef _WIN32
static CRITICAL_SECTION g_lock;
static LARGE_INTEGER g_q0, g_freq;
static FILE *g_file = NULL;
static HANDLE g_thread = NULL;
static HANDLE g_wake = NULL;       /* manual-reset event: set at stop so the drain thread wakes at once (WG-6760) */
static HANDLE g_ready = NULL;      /* manual-reset event: set when the file is open or will never be (WG-6760) */
static CRITICAL_SECTION g_open_cs; /* serialises the file open against stop */
static uint64_t g_epoch = 0;       /* the wall clock (Unix ns) at t = 0, taken at arm so the timeline matches the rings */
static uint64_t g_fin_ws = 0, g_fin_private = 0, g_fin_cpu = 0; /* the peaks and CPU time kept at stop for the owner */

static uint64_t now_ns(void) {
  LARGE_INTEGER q;
  QueryPerformanceCounter(&q);
  uint64_t d = (uint64_t)(q.QuadPart - g_q0.QuadPart);
  uint64_t f = (uint64_t)g_freq.QuadPart;
  return (d / f) * 1000000000ULL + ((d % f) * 1000000000ULL) / f;
}

/* Id of a name, interning it on first use.  Id 0 is "<overflow>" (table full). */
static uint32_t name_intern_c(const char *p, size_t n) {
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

static uint32_t name_intern(b_lean_obj_arg s) { return name_intern_c(lean_string_cstr(s), lean_string_size(s) - 1); }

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
  if (!r->buf) {
    __atomic_fetch_add(&g_overflow, 1, __ATOMIC_RELAXED);
    if (kind == TEL_ATTR_STR) free((void *)(uintptr_t)value);
    return;
  }
  uint64_t h = r->head;
  uint64_t t = __atomic_load_n(&r->tail, __ATOMIC_ACQUIRE);
  if (h - t >= TEL_RING_CAP) {
    __atomic_fetch_add(&r->dropped, 1, __ATOMIC_RELAXED);
    if (kind == TEL_ATTR_STR) free((void *)(uintptr_t)value);
    return;
  }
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
  case TEL_ATTR_STR: {
    const char *v = (const char *)(uintptr_t)x->value;
    ob_str("{\"k\":\"a\",\"id\":"); ob_u64(x->id);
    ob_str(",\"n\":"); write_json_str(nm, nl);
    ob_str(",\"s\":"); write_json_str(v ? v : "", v ? strlen(v) : 0);
    ob_str(",\"tid\":"); ob_u64(x->tid); ob_str("}\n");
    free((void *)v);
    break;
  }
  case TEL_ATTR_NUM:
    ob_str("{\"k\":\"a\",\"id\":"); ob_u64(x->id);
    ob_str(",\"n\":"); write_json_str(nm, nl);
    ob_str(",\"v\":"); ob_u64(x->value);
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

static uint64_t ft_ns(FILETIME f) { return ((((uint64_t)f.dwHighDateTime) << 32) | f.dwLowDateTime) * 100ULL; }

/* The process gauges (`g` records, the value at time t): working set, private bytes and CPU time (user + kernel).
   With `final`, also the peaks.  Written by the drain thread every TEL_FLUSH_MS, so a killed process keeps them. */
/* Cumulative requested bytes at the linked Lean allocation boundaries.
   Each writer owns its counters. Readers take relaxed snapshots; no global
   atomic increment or recorder allocation on the allocation hot path. */
typedef struct { uint64_t bytes, calls, pad[6]; } alloc_totals;
static alloc_totals allocs[TEL_MAX_RINGS];
static __thread alloc_totals *local_allocs;
static unsigned nallocs;
static inline void allocated(size_t size) {
  if (!__atomic_load_n(&g_on, __ATOMIC_RELAXED)) return;
  alloc_totals *a = local_allocs;
  if (!a) {
    unsigned j = __atomic_fetch_add(&nallocs, 1, __ATOMIC_RELAXED);
    a = local_allocs = j < TEL_MAX_RINGS ? &allocs[j] : (alloc_totals *)1;
  }
  if (a == (alloc_totals *)1) return;
  __atomic_store_n(&a->bytes,__atomic_load_n(&a->bytes,__ATOMIC_RELAXED)+size,__ATOMIC_RELAXED);
  __atomic_store_n(&a->calls,__atomic_load_n(&a->calls,__ATOMIC_RELAXED)+1,__ATOMIC_RELAXED);
}
extern lean_object *__real_lean_alloc_object(size_t);
extern lean_object *__real_lean_alloc_small_object_core(unsigned);
lean_object *__wrap_lean_alloc_object(size_t sz) {
  allocated(sz); return __real_lean_alloc_object(sz);
}
lean_object *__wrap_lean_alloc_small_object_core(unsigned sz) {
  allocated(sz); return __real_lean_alloc_small_object_core(sz);
}
static void gauge(const char *name, uint64_t v, uint64_t t) {
  ob_str("{\"k\":\"g\",\"n\":\""); ob_str(name); ob_str("\",\"v\":"); ob_u64(v);
  ob_str(",\"t\":"); ob_u64(t); ob_str("}\n");
}
static void profile_gauges(uint64_t t) {
  IO_COUNTERS io;
  if (GetProcessIoCounters(GetCurrentProcess(), &io)) {
    gauge("proc.read_bytes",io.ReadTransferCount,t);
    gauge("proc.write_bytes",io.WriteTransferCount,t);
  }
  unsigned n = __atomic_load_n(&nallocs,__ATOMIC_RELAXED);
  uint64_t bytes = 0, calls = 0;
  for (unsigned j = 0; j < n && j < TEL_MAX_RINGS; j++) {
    bytes += __atomic_load_n(&allocs[j].bytes,__ATOMIC_RELAXED);
    calls += __atomic_load_n(&allocs[j].calls,__ATOMIC_RELAXED);
  }
  gauge("alloc.requested_bytes",bytes,t);
  gauge("alloc.calls",calls,t);
  if (n > TEL_MAX_RINGS) gauge("alloc.omitted_threads",n-TEL_MAX_RINGS,t);
}

static void write_gauges(int final) {
  profile_gauges(now_ns());
  PROCESS_MEMORY_COUNTERS_EX pm;
  memset(&pm, 0, sizeof pm);
  pm.cb = sizeof pm;
  uint64_t t = now_ns();
  char line[256];
  if (K32GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS *)&pm, sizeof pm)) {
    snprintf(line, sizeof line, "{\"k\":\"g\",\"n\":\"proc.ws_bytes\",\"v\":%llu,\"t\":%llu}\n"
             "{\"k\":\"g\",\"n\":\"proc.private_bytes\",\"v\":%llu,\"t\":%llu}\n",
             (unsigned long long)pm.WorkingSetSize, (unsigned long long)t, (unsigned long long)pm.PrivateUsage,
             (unsigned long long)t);
    ob_str(line);
    if (final) {
      snprintf(line, sizeof line, "{\"k\":\"g\",\"n\":\"proc.peak_ws_bytes\",\"v\":%llu,\"t\":%llu}\n"
               "{\"k\":\"g\",\"n\":\"proc.peak_private_bytes\",\"v\":%llu,\"t\":%llu}\n",
               (unsigned long long)pm.PeakWorkingSetSize, (unsigned long long)t,
               (unsigned long long)pm.PeakPagefileUsage, (unsigned long long)t);
      ob_str(line);
      g_fin_ws = pm.PeakWorkingSetSize;
      g_fin_private = pm.PeakPagefileUsage;
    }
  }
  FILETIME c, e, k, u;
  if (GetProcessTimes(GetCurrentProcess(), &c, &e, &k, &u)) {
    snprintf(line, sizeof line, "{\"k\":\"g\",\"n\":\"proc.cpu_ns\",\"v\":%llu,\"t\":%llu}\n",
             (unsigned long long)(ft_ns(k) + ft_ns(u)), (unsigned long long)t);
    ob_str(line);
    if (final) g_fin_cpu = ft_ns(k) + ft_ns(u);
  }
  ob_flush();
}

/* Automatic native PC sampling. Only this process's own threads are eligible.
   Run on the existing recorder thread. Never acquire a lock, allocate, resolve
   symbols or write a file while another thread is suspended. */
#if defined(_WIN32) && defined(__x86_64__)
#include <tlhelp32.h>
#define MAX_WATCH 128
#define SYMBOL_SLOTS 8192
typedef struct { HANDLE h; DWORD tid; uint64_t cpu; } watch;
static watch watched[MAX_WATCH];
static DWORD rvas[SYMBOL_SLOTS];
static unsigned missed, nwatch;
static ULONGLONG refresh_at, sample_at;
static int sample_period = 20;

static void refresh_threads(void) {
  DWORD self = GetCurrentThreadId(), pid = GetCurrentProcessId();
  for (unsigned i = 0; i < nwatch; ) {
    if (WaitForSingleObject(watched[i].h, 0) == WAIT_TIMEOUT) { ++i; continue; }
    CloseHandle(watched[i].h);
    watched[i] = watched[--nwatch];
  }
  HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
  if (snap == INVALID_HANDLE_VALUE) { ++missed; return; }
  THREADENTRY32 e = {0};
  e.dwSize = sizeof e;
  if (Thread32First(snap, &e)) do {
    if (e.th32OwnerProcessID != pid || e.th32ThreadID == self) continue;
    unsigned i = 0;
    while (i < nwatch && watched[i].tid != e.th32ThreadID) ++i;
    if (i < nwatch) continue;
    if (nwatch == MAX_WATCH) { ++missed; break; }
    HANDLE h = OpenThread(THREAD_QUERY_INFORMATION | THREAD_SUSPEND_RESUME |
                          THREAD_GET_CONTEXT | SYNCHRONIZE, FALSE, e.th32ThreadID);
    if (!h || GetProcessIdOfThread(h) != pid) { if (h) CloseHandle(h); ++missed; continue; }
    watched[nwatch++] = (watch){h, e.th32ThreadID, 0};
  } while (Thread32Next(snap, &e));
  CloseHandle(snap);
}

static unsigned slot_of(DWORD rva) {
  unsigned i = ((rva >> 4) * 2654435761u) % SYMBOL_SLOTS;
  for (unsigned n = 0; n < SYMBOL_SLOTS; ++n) {
    if (!rvas[i] || rvas[i] == rva) return i;
    i = (i + 1) % SYMBOL_SLOTS;
  }
  return SYMBOL_SLOTS;
}

/* Only unwind static x64 function tables in the executable and the runtimes
   the process already loaded. Keep module references until sampling stops.
   No loader queries, symbol lookups, IO or heap operations while suspended. */
#define DEPTH 16
typedef struct {
  HMODULE base;
  DWORD size;
  PRUNTIME_FUNCTION table;
  DWORD count;
  const char *name;
  const char **exports;
} image_info;
static image_info images[8];
static unsigned nimages;
typedef struct { unsigned module; DWORD rva; } frame;

static void load_images(void) {
  const char *libs[] = {NULL,"ntdll.dll","kernelbase.dll","kernel32.dll","libleanshared.dll",
                         "libleanshared_1.dll","libleanshared_2.dll","libInit_shared.dll"};
  for (unsigned i = 0; i < sizeof libs / sizeof *libs; ++i) {
    HMODULE h;
    if (!GetModuleHandleExA(0, libs[i], &h)) continue;
    const unsigned char *base = (const unsigned char *)h;
    const IMAGE_NT_HEADERS *nt = (const IMAGE_NT_HEADERS *)(base + ((IMAGE_DOS_HEADER *)base)->e_lfanew);
    const IMAGE_DATA_DIRECTORY *dirs = nt->OptionalHeader.DataDirectory;
    IMAGE_DATA_DIRECTORY ex = dirs[IMAGE_DIRECTORY_ENTRY_EXCEPTION];
    image_info *m = &images[nimages++];
    *m = (image_info){h,nt->OptionalHeader.SizeOfImage,(PRUNTIME_FUNCTION)(base + ex.VirtualAddress),
                      ex.Size / sizeof(RUNTIME_FUNCTION),libs[i],NULL};
    /* Exact exported entry points only. Names remain in the loaded image. */
    IMAGE_DATA_DIRECTORY exp = dirs[IMAGE_DIRECTORY_ENTRY_EXPORT];
    if (!i || !exp.Size || !m->count) continue;
    m->exports = calloc(m->count, sizeof(char *));
    if (!m->exports) continue;
    const IMAGE_EXPORT_DIRECTORY *e = (const IMAGE_EXPORT_DIRECTORY *)(base + exp.VirtualAddress);
    const DWORD *names = (const DWORD *)(base + e->AddressOfNames);
    const DWORD *functions = (const DWORD *)(base + e->AddressOfFunctions);
    const WORD *ord = (const WORD *)(base + e->AddressOfNameOrdinals);
    for (DWORD k = 0; k < e->NumberOfNames; k++) {
      DWORD addr = functions[ord[k]], lo = 0, hi = m->count;
      while (lo < hi) {
        DWORD j = lo + (hi - lo) / 2;
        if (m->table[j].BeginAddress < addr) lo = j + 1; else hi = j;
      }
      if (lo < m->count && m->table[lo].BeginAddress == addr)
        m->exports[lo] = (const char *)(base + names[k]);
    }
  }
}

static unsigned capture(CONTEXT *c, frame *stack) {
  unsigned depth = 0;
  while (depth < DEPTH && c->Rip) {
    unsigned i = 0;
    while (i < nimages && c->Rip - (DWORD64)images[i].base >= images[i].size) i++;
    if (i == nimages) { stack[depth++] = (frame){i,0}; break; }
    image_info *m = &images[i];
    DWORD rva = (DWORD)(c->Rip - (DWORD64)m->base);
    DWORD lo = 0, hi = m->count;
    while (lo < hi) {
      DWORD j = lo + (hi - lo) / 2;
      if (m->table[j].EndAddress <= rva) lo = j + 1; else hi = j;
    }
    if (lo == m->count || m->table[lo].BeginAddress > rva) {
      /* No unwind info: preserve the leaf as unknown, never guess a caller. */
      stack[depth++] = (frame){i,0}; break;
    }
    stack[depth++] = (frame){i,lo + 1};
    if (depth == DEPTH) break;
    DWORD64 old = c->Rsp, establisher;
    PVOID handler;
    RtlVirtualUnwind(UNW_FLAG_NHANDLER,(DWORD64)m->base,c->Rip,&m->table[lo],
                     c,&handler,&establisher,NULL);
    if (c->Rsp <= old) break;
  }
  return depth;
}

static DWORD primary(frame f) {
  return f.module ? 0 : f.rva ? images[0].table[f.rva-1].BeginAddress : 1;
}

static void write_frame(frame f) {
  if (!f.module) {
    DWORD rva = primary(f);
    if (rva > 1) {
      unsigned s = slot_of(rva);
      if (s < SYMBOL_SLOTS) rvas[s] = rva;
      else { ++missed; rva = 1; }
    }
    ob_u64(rva);
  } else if (f.module < nimages) {
    image_info *m = &images[f.module];
    const char *s = f.rva && m->exports ? m->exports[f.rva-1] : NULL;
    char label[512];
    snprintf(label, sizeof label, "%s!%s",m->name,s ? s : "[unknown]");
    write_json_str(label,strlen(label));
  } else ob_u64(0);
}

static void sample_active(ULONGLONG now) {
  if (!sample_period || now < sample_at) return;
  sample_at = now + sample_period;
  if (!nimages) load_images();
  if (!nimages) return;
  int refresh = now >= refresh_at;
  if (refresh) { refresh_threads(); refresh_at = now + 500; }
  for (unsigned i = 0; i < nwatch; ++i) {
    watch *w = &watched[i];
    FILETIME c, e, k, u;
    if (!GetThreadTimes(w->h, &c, &e, &k, &u)) continue;
    uint64_t cpu = ft_ns(k) + ft_ns(u);
    int active = cpu != w->cpu;
    if (!active && !refresh) continue;
    w->cpu = cpu;
    CONTEXT ctx = {0};
    ctx.ContextFlags = CONTEXT_FULL;
    frame stack[DEPTH];
    if (SuspendThread(w->h) == (DWORD)-1) { ++missed; continue; }
    unsigned n = GetThreadContext(w->h,&ctx) ? capture(&ctx,stack) : 0;
    ResumeThread(w->h);
    if (!n) { ++missed; continue; }
    uint64_t t = now_ns();
    if (active) {
      ob_str("{\"k\":\"sample\",\"rva\":"); ob_u64(primary(stack[0]));
      ob_str(",\"tid\":"); ob_u64(w->tid);
      ob_str(",\"t\":"); ob_u64(t); ob_str("}\n");
    }
    ob_str("{\"k\":\"stack\",\"n\":"); ob_str(active ? "\"cpu\"" : "\"idle\"");
    ob_str(",\"tid\":"); ob_u64(w->tid);
    ob_str(",\"t\":"); ob_u64(t);
    ob_str(",\"frames\":[");
    for (unsigned j = 0; j < n; ++j) { if (j) ob_chr(','); write_frame(stack[j]); }
    ob_str("]}\n");
  }
}
/* Resolve only exact function starts against this build's COFF table.
   Keep the dictionary in the trace so replacing the binary cannot relabel it. */
static void symbols(const unsigned char *data, size_t size) {
  if (size < sizeof(IMAGE_DOS_HEADER)) return;
  size_t offset = ((IMAGE_DOS_HEADER *)data)->e_lfanew;
  if (offset > size || size - offset < sizeof(IMAGE_NT_HEADERS)) return;
  const IMAGE_NT_HEADERS *nt = (const IMAGE_NT_HEADERS *)(data + offset);
  const IMAGE_FILE_HEADER *fh = &nt->FileHeader;
  size_t pos = fh->PointerToSymbolTable, count = fh->NumberOfSymbols;
  if (!pos || pos > size || count > (size - pos) / sizeof(IMAGE_SYMBOL)) return;
  const IMAGE_SYMBOL *table = (const IMAGE_SYMBOL *)(data + pos);
  const unsigned char *strings = (const unsigned char *)(table + count);
  const IMAGE_SECTION_HEADER *sections = IMAGE_FIRST_SECTION(nt);
  if ((const unsigned char *)(sections + fh->NumberOfSections) > data + size) return;
  for (size_t i = 0; i < count; i += 1 + table[i].NumberOfAuxSymbols) {
    const IMAGE_SYMBOL *s = table + i;
    if (s->SectionNumber <= 0 || s->SectionNumber > fh->NumberOfSections ||
        (s->Type >> 4) != IMAGE_SYM_DTYPE_FUNCTION) continue;
    DWORD rva = sections[s->SectionNumber-1].VirtualAddress + s->Value;
    unsigned slot = slot_of(rva);
    if (slot == SYMBOL_SLOTS || rvas[slot] != rva) continue;
    const char *name = (const char *)s->N.ShortName;
    size_t len = 8;
    if (!s->N.Name.Short) {
      if (s->N.Name.Long >= (size_t)(data + size - strings)) continue;
      name = (const char *)(strings + s->N.Name.Long);
      len = data + size - (const unsigned char *)name;
    }
    len = strnlen(name, len > 2048 ? 2048 : len);
    ob_str("{\"k\":\"symbol\",\"rva\":"); ob_u64(rva);
    ob_str(",\"n\":"); write_json_str(name, len); ob_str("}\n");
  }
}

static void finish_samples(void) {
  for (unsigned i = 0; i < nimages; i++) {
    free(images[i].exports);
    if (images[i].name) FreeLibrary(images[i].base);
  }
  for (unsigned i = 0; i < nwatch; ++i) CloseHandle(watched[i].h);
  if (missed) {
    ob_str("{\"k\":\"c\",\"n\":\"sampling.missed\",\"v\":");
    ob_u64(missed); ob_str("}\n");
  }
  unsigned s = 0;
  while (s < SYMBOL_SLOTS && !rvas[s]) ++s;
  if (s == SYMBOL_SLOTS) return;
  WCHAR path[32768];
  DWORD n = GetModuleFileNameW(NULL, path, 32768);
  if (!n || n >= 32768) return;
  HANDLE f = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ|FILE_SHARE_DELETE,
                         NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  if (f == INVALID_HANDLE_VALUE) return;
  LARGE_INTEGER size;
  if (GetFileSizeEx(f, &size)) {
    HANDLE map = CreateFileMappingW(f, NULL, PAGE_READONLY, 0, 0, NULL);
    if (map) {
      const unsigned char *data = MapViewOfFile(map, FILE_MAP_READ, 0, 0, 0);
      if (data) { symbols(data, (size_t)size.QuadPart); UnmapViewOfFile(data); }
      CloseHandle(map);
    }
  }
  CloseHandle(f);
}
#else
static void sample_active(ULONGLONG now) { (void)now; }
static void finish_samples(void) {}
#endif

static DWORD WINAPI drain_main(LPVOID arg) {
  (void)arg;
  /* WG-6760: records wait in the rings until the file is open; stop also sets g_ready, so this returns then too */
  WaitForSingleObject(g_ready, INFINITE);
  if (!g_file) return 0;
  ULONGLONG last = GetTickCount64();
#ifdef __x86_64__
  const char *period = getenv("NOEMA_SAMPLE_MS");
  if (period && *period) {
    int ms = atoi(period);
    if (ms == 0 || (ms >= 5 && ms <= 1000)) sample_period = ms;
  }
  sample_at = last + sample_period;
#endif
  write_gauges(0);
  fflush(g_file);
  for (;;) {
    int stop = __atomic_load_n(&g_stop, __ATOMIC_ACQUIRE);
    size_t n = drain_pass();
    if (stop && n == 0) break;
    ULONGLONG now = GetTickCount64();
    if (!stop) sample_active(now);
    if (now - last >= TEL_FLUSH_MS) {
      /* the periodic flush: what was drained reaches the file even if the process is killed next */
      write_gauges(0);
      fflush(g_file);
      last = now;
    }
    /* WG-6760: wait on the wake event, not Sleep: Sleep rounds to the timer tick (about 15.6 ms), which made every stop
       wait a tick or more; the event is set at stop, so the thread drains and exits at once */
    WaitForSingleObject(g_wake, n ? 1 : 5);
  }
  write_gauges(1);
  finish_samples();
  ob_flush();
  write_drops();
  fflush(g_file);
  return 0;
}

static void stop_impl(void) {
  if (g_state != 1) return;
  __atomic_store_n(&g_on, 0, __ATOMIC_RELEASE);
  EnterCriticalSection(&g_open_cs);  /* an open still running on another thread finishes first */
  __atomic_store_n(&g_stop, 1, __ATOMIC_RELEASE);
  SetEvent(g_ready);
  SetEvent(g_wake);
  LeaveCriticalSection(&g_open_cs);
  WaitForSingleObject(g_thread, INFINITE);
  CloseHandle(g_thread);
  g_thread = NULL;
  CloseHandle(g_wake);
  g_wake = NULL;
  CloseHandle(g_ready);
  g_ready = NULL;
  if (g_file) { fclose(g_file); g_file = NULL; }
  g_state = 2;
}

static void stop_at_exit(void) { stop_impl(); }
#else
/* The journal records only on Windows. Elsewhere the package still links with `--wrap` for the two allocation
   entry points, so the wrappers pass straight through and nothing is counted. */
extern lean_object *__real_lean_alloc_object(size_t);
extern lean_object *__real_lean_alloc_small_object_core(unsigned);
lean_object *__wrap_lean_alloc_object(size_t sz) { return __real_lean_alloc_object(sz); }
lean_object *__wrap_lean_alloc_small_object_core(unsigned sz) { return __real_lean_alloc_small_object_core(sz); }
#endif /* _WIN32 */

/* ---- Lean interface ---- */

/* Pure-looking flag read; the argument is the unit value. */
LEAN_EXPORT uint8_t noema_tel_enabled(lean_obj_arg u) {
  (void)u;
  return __atomic_load_n(&g_on, __ATOMIC_RELAXED);
}

#ifdef _WIN32
/* Arms the recorder (WG-6760): from here the records of the calling threads are kept in their rings, and the drain
   thread waits for the file.  noema_tel_open gives it the file.  Returns 0 when it cannot arm. */
static int arm_impl(void) {
  if (g_state != 0) return 0;
  InitializeCriticalSection(&g_lock);
  InitializeCriticalSection(&g_open_cs);
  QueryPerformanceFrequency(&g_freq);
  QueryPerformanceCounter(&g_q0);
  FILETIME wall;
  GetSystemTimePreciseAsFileTime(&wall);
  g_epoch = (uint64_t)(ft_ns(wall) - 11644473600000000000ULL);
  g_names[0] = (char *)"<overflow>"; g_name_len[0] = 10;
  g_stop = 0;
  g_ready = CreateEventW(NULL, TRUE, FALSE, NULL);
  g_wake = g_ready ? CreateEventW(NULL, TRUE, FALSE, NULL) : NULL;
  g_thread = g_wake ? CreateThread(NULL, 0, drain_main, NULL, 0, NULL) : NULL;
  if (!g_thread) {
    if (g_ready) CloseHandle(g_ready);
    if (g_wake) CloseHandle(g_wake);
    g_ready = NULL; g_wake = NULL;
    return 0;
  }
  g_state = 1;
  __atomic_store_n(&g_on, 1, __ATOMIC_RELEASE);
  atexit(stop_at_exit);
  return 1;
}

/* Opens PATH for the armed recorder and writes its header (run id, pid, epoch).  Returns 0 when the file cannot be
   created, or when recording has already stopped; then recording is off and the drain thread is released. */
static int open_impl(const char *path) {
  int wn = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
  if (wn <= 0) { SetEvent(g_ready); __atomic_store_n(&g_on, 0, __ATOMIC_RELEASE); return 0; }
  wchar_t *wp = (wchar_t *)malloc(sizeof(wchar_t) * (size_t)wn);
  FILE *f = NULL;
  if (wp) {
    MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wp, wn);
    f = _wfopen(wp, L"wb");
    free(wp);
  }
  int ok = 0;
  EnterCriticalSection(&g_open_cs);
  if (f && g_state == 1 && !g_stop) {
    static char fbuf[1 << 20];
    setvbuf(f, fbuf, _IOFBF, sizeof fbuf);
    fprintf(f, "{\"schema\":\"noema-telemetry\",\"version\":1,\"unit\":\"ns\",\"clock\":\"QueryPerformanceCounter\",\"pid\":%lu,\"epoch_ns\":%llu",
            (unsigned long)GetCurrentProcessId(), (unsigned long long)g_epoch);
    if (g_run) {
      g_olen = 0;
      ob_str(",\"run\":"); write_json_str(g_run, strlen(g_run));
      fwrite(g_obuf, 1, g_olen, f); g_olen = 0;
    }
    fputs("}\n", f);
    fflush(f);
    g_file = f;
    f = NULL;
    ok = 1;
  }
  if (f) fclose(f);
  if (!ok) __atomic_store_n(&g_on, 0, __ATOMIC_RELEASE);
  SetEvent(g_ready);
  LeaveCriticalSection(&g_open_cs);
  return ok;
}
#endif /* _WIN32 */

/* Arms the recorder (WG-6760): records are kept in memory until noema_tel_open gives them a file, so the caller
   does not wait for the file.  Returns false when it cannot arm. */
LEAN_EXPORT lean_obj_res noema_tel_arm(void) {
#ifdef _WIN32
  return lean_io_result_mk_ok(lean_box(arm_impl()));
#else
  return lean_io_result_mk_ok(lean_box(0));
#endif
}

/* Gives the armed recorder its file: PATH (JSON Lines), written from now on by the drain thread.  Returns false if the
   file cannot be created; recording is then off. */
LEAN_EXPORT lean_obj_res noema_tel_open(b_lean_obj_arg path) {
#ifdef _WIN32
  return lean_io_result_mk_ok(lean_box(open_impl(lean_string_cstr(path))));
#else
  (void)path;
  return lean_io_result_mk_ok(lean_box(0));
#endif
}

/* Starts recording into PATH at once (arm and open).  Returns false if it cannot start (already started, or the file
   cannot be created). */
LEAN_EXPORT lean_obj_res noema_tel_start(b_lean_obj_arg path) {
#ifdef _WIN32
  if (!arm_impl()) return lean_io_result_mk_ok(lean_box(0));
  if (!open_impl(lean_string_cstr(path))) { stop_impl(); return lean_io_result_mk_ok(lean_box(0)); }
  return lean_io_result_mk_ok(lean_box(1));
#else
  (void)path;
  return lean_io_result_mk_ok(lean_box(0));
#endif
}

/* The peaks and CPU time of this process as written at stop (after noema_tel_stop): 0 peak working set, 1 peak
   private bytes, 2 CPU time (ns).  Zero before stop or when not on Windows. */
LEAN_EXPORT lean_obj_res noema_tel_final(uint8_t which) {
  uint64_t v = 0;
#ifdef _WIN32
  v = which == 0 ? g_fin_ws : which == 1 ? g_fin_private : g_fin_cpu;
#else
  (void)which;
#endif
  return lean_io_result_mk_ok(lean_box_uint64(v));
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

/* The process memory now: 0 working set, 1 private bytes (commit), 2 peak working set, 3 peak private bytes; 0 when
   off or not on Windows.  Used for the memory of a stage at its begin and end (`Telemetry.stage`). */
LEAN_EXPORT uint64_t noema_tel_mem(uint8_t which) {
#ifdef _WIN32
  if (!__atomic_load_n(&g_on, __ATOMIC_RELAXED)) return 0;
  PROCESS_MEMORY_COUNTERS_EX pm;
  memset(&pm, 0, sizeof pm);
  pm.cb = sizeof pm;
  if (!K32GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS *)&pm, sizeof pm)) return 0;
  switch (which) {
  case 0: return pm.WorkingSetSize;
  case 1: return pm.PrivateUsage;
  case 2: return pm.PeakWorkingSetSize;
  default: return pm.PeakPagefileUsage;
  }
#else
  (void)which;
  return 0;
#endif
}

/* Sets the run id written in the header (`--telemetry-run=ID`); before start only. */
LEAN_EXPORT lean_obj_res noema_tel_set_run(b_lean_obj_arg id) {
#ifdef _WIN32
  if (g_state == 0) {
    size_t n = lean_string_size(id) - 1;
    char *c = (char *)malloc(n + 1);
    if (c) { memcpy(c, lean_string_cstr(id), n); c[n] = 0; free(g_run); g_run = c; }
  }
#else
  (void)id;
#endif
  return lean_io_result_mk_ok(lean_box(0));
}

/* Attaches KEY = VALUE (a string) to the innermost open span of this thread. */
LEAN_EXPORT lean_obj_res noema_tel_attr(b_lean_obj_arg key, b_lean_obj_arg value) {
#ifdef _WIN32
  if (__atomic_load_n(&g_on, __ATOMIC_RELAXED) && t_depth) {
    tel_ring *r = ring_get();
    size_t n = lean_string_size(value) - 1;
    char *c = (char *)malloc(n + 1);
    if (c) {
      memcpy(c, lean_string_cstr(value), n); c[n] = 0;
      emit(r, TEL_ATTR_STR, name_intern(key), t_stack[(t_depth - 1) % TEL_STACK], 0, (uint64_t)(uintptr_t)c);
    }
  }
#else
  (void)key; (void)value;
#endif
  return lean_io_result_mk_ok(lean_box(0));
}

/* Attaches KEY = N (a number) to the innermost open span of this thread. */
LEAN_EXPORT lean_obj_res noema_tel_attr_num(b_lean_obj_arg key, uint64_t n) {
#ifdef _WIN32
  if (__atomic_load_n(&g_on, __ATOMIC_RELAXED) && t_depth) {
    tel_ring *r = ring_get();
    emit(r, TEL_ATTR_NUM, name_intern(key), t_stack[(t_depth - 1) % TEL_STACK], 0, n);
  }
#else
  (void)key; (void)n;
#endif
  return lean_io_result_mk_ok(lean_box(0));
}

/* The C side (WG-6711): spans and numeric attributes for C code linked into the same executable (the sandbox launcher's
   phases).  The same records as the Lean calls; 0 / nothing when telemetry is off. */
uint64_t noema_tel_cbegin(const char *name) {
  uint64_t id = 0;
#ifdef _WIN32
  if (__atomic_load_n(&g_on, __ATOMIC_RELAXED)) {
    tel_ring *r = ring_get();
    uint32_t nid = name_intern_c(name, strlen(name));
    uint32_t d = t_depth;
    uint64_t parent = d ? t_stack[(d - 1) % TEL_STACK] : 0;
    id = r->buf ? (((uint64_t)r->idx << 40) | (++r->seq)) : 0;
    t_stack[d % TEL_STACK] = id;
    t_depth = d + 1;
    emit(r, TEL_BEGIN, nid, id, parent, 0);
  }
#else
  (void)name;
#endif
  return id;
}

void noema_tel_cend(uint64_t id) {
#ifdef _WIN32
  if (__atomic_load_n(&g_on, __ATOMIC_RELAXED)) {
    if (t_depth) t_depth--;
    if (id && t_ring) emit(t_ring, TEL_END, 0, id, 0, 0);
  }
#else
  (void)id;
#endif
}

void noema_tel_cattr_num(const char *key, uint64_t n) {
#ifdef _WIN32
  if (__atomic_load_n(&g_on, __ATOMIC_RELAXED) && t_depth) {
    tel_ring *r = ring_get();
    emit(r, TEL_ATTR_NUM, name_intern_c(key, strlen(key)), t_stack[(t_depth - 1) % TEL_STACK], 0, n);
  }
#else
  (void)key; (void)n;
#endif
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

/* ---- run journal support (WG-6760): process environment, identity and clock for NoemaShell/Journal.lean ---- */

/* Sets (or replaces) the environment variable NAME in this process; children started afterwards inherit it. */
LEAN_EXPORT lean_obj_res noema_tel_setenv(b_lean_obj_arg name, b_lean_obj_arg value) {
#ifdef _WIN32
  int wn = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, lean_string_cstr(name), -1, NULL, 0);
  int wv = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, lean_string_cstr(value), -1, NULL, 0);
  if (wn > 0 && wv > 0) {
    wchar_t *pn = (wchar_t *)malloc(sizeof(wchar_t) * (size_t)wn);
    wchar_t *pv = (wchar_t *)malloc(sizeof(wchar_t) * (size_t)wv);
    if (pn && pv) {
      MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, lean_string_cstr(name), -1, pn, wn);
      MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, lean_string_cstr(value), -1, pv, wv);
      SetEnvironmentVariableW(pn, pv);
    }
    free(pn); free(pv);
  }
#else
  (void)name; (void)value;
#endif
  return lean_io_result_mk_ok(lean_box(0));
}

/* This process's id. */
LEAN_EXPORT uint32_t noema_tel_pid(lean_obj_arg u) {
  (void)u;
#ifdef _WIN32
  return (uint32_t)GetCurrentProcessId();
#else
  return 0;
#endif
}

/* The wall clock in Unix milliseconds. */
LEAN_EXPORT uint64_t noema_tel_wall_ms(lean_obj_arg u) {
  (void)u;
#ifdef _WIN32
  FILETIME wall;
  GetSystemTimePreciseAsFileTime(&wall);
  return (ft_ns(wall) - 11644473600000000000ULL) / 1000000ULL;
#else
  return 0;
#endif
}

/* Identity of a running process: its creation time (FILETIME units of 100 ns, nonzero), or 0 when the process does not
   exist or has exited. A lock that records (pid, identity) is live exactly while this gives the recorded identity. */
LEAN_EXPORT uint64_t noema_proc_ident(uint32_t pid) {
#ifdef _WIN32
  if (pid == 0) return 0;
  HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, (DWORD)pid);
  if (!h) return 0;
  DWORD code = 0;
  uint64_t ident = 0;
  if (GetExitCodeProcess(h, &code) && code == STILL_ACTIVE) {
    FILETIME c, e, k, u;
    if (GetProcessTimes(h, &c, &e, &k, &u)) ident = ft_ns(c) / 100ULL;
  }
  CloseHandle(h);
  return ident;
#else
  (void)pid;
  return 0;
#endif
}
