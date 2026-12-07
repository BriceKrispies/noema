/*
 * noema_nyn_rt.c: the host of a nyn step program, as Noema's own part (WG-6470).
 *
 * What nyn's `nyn_runtime` and `nyn_work` objects give a program, written here from the contract in
 * `abi/nyn_runtime.h`, for the programs that read and write files (the bake tools): the host loop (arguments, the
 * options `--ticks`, `--fixed-step`, `--heap-cap`, `--workers`, `--threads`, the init/step/dispatch/take loop, the exit
 * command), the buffer storage the compiled program allocates from (`nyn_buffer_*`), the C math the program's `foreign
 * pure` declarations call (`nyn_crt_*`), `nyn_str_compare`, the guard-failure report (`nyn_trap`) and the work executor's
 * two entries (`nyn_work_pool_current`, `nyn_work_dispatch`).  It is appended to the executor unit built by
 * `plugins/nyn/scripts/build-fx-object.sh`, after `noema_fx_nyn.c`, so a tool links this one object and nothing of nyn.
 *
 * Where the OS is touched.  The default role of the unit is the program role of the PE policy (no OS function), and every
 * function here that needs the OS is placed in an input section of its own, which the policy `nyn-bake`
 * (`Noema.Pe.nynBake`) gives a role with an explicit list:
 *   .nxcrt    LoadLibraryW, GetProcAddress: the math entries resolve ucrtbase.dll's export of the same name (the
 *             reference's math is the Universal C Runtime's: the same last bits, see below);
 *   .nxwork   the worker threads of a parallel operation (thread, lock and condition-variable functions);
 *   .nxclock  the performance counter, for the tick event's delta.
 * The buffer storage uses the C library's malloc and free (program role: memory functions only).
 *
 * What is the same as nyn's, and what is not.  The program-visible behaviour is: a buffer's block never moves, a
 * zero-byte request owns no block and answers NULL, the step arena is reclaimed at once between steps, the state heap
 * obeys `--heap-cap MIB` (a request that would pass it is the defined trap), a parallel operation computes every lane
 * exactly once in a chunk that never overlaps another (so, the steps being pure, the result equals the sequential one).
 * Not the same: the size classes of the state heap (here the C library's), the failure report names the check code, its
 * operands and nothing of the source site, and the host options that replay, record, restore or snapshot a run and the
 * frame report are refused (exit 2): none of them is used by a tool that only reads and writes files.
 */

#include <stdatomic.h>
#include <xmmintrin.h>
#include <windows.h>

/* ---- storage: the step arena and the state heap ---- */

#define NX_CRT __attribute__((section(".nxcrt"), noinline))
#define NX_WORK __attribute__((section(".nxwork"), noinline))
#define NX_CLOCK __attribute__((section(".nxclock"), noinline))

int nyn_buffer_grow_fast_ok = 0; /* the compiled program answers no in-class grow itself: every grow comes here */

static _Atomic int rt_spin;
static void rt_lock_take(void) {
  while (atomic_exchange_explicit(&rt_spin, 1, memory_order_acquire) != 0) _mm_pause();
}
static void rt_lock_drop(void) { atomic_store_explicit(&rt_spin, 0, memory_order_release); }

static _Atomic uint64_t rt_state_live;
static _Atomic uint64_t rt_state_high;
static uint64_t rt_state_cap; /* bytes; 0: no cap */
static _Atomic uint64_t rt_allocs[2], rt_releases[2];

_Noreturn static void rt_fail(const char *what, uint64_t a, uint64_t b) {
  fflush(stdout);
  fprintf(stderr, "nyn: %s (%llu, %llu)\n", what, (unsigned long long)a, (unsigned long long)b);
  fflush(stderr);
  abort();
}

/* a block of `bytes` aligned to `align`; the C library's block address sits just below it */
static void *rt_block(size_t bytes, size_t align) {
  uintptr_t user;
  void *raw;
  if (align < 16) align = 16;
  if ((align & (align - 1)) != 0) rt_fail("an invalid alignment", align, 0);
  raw = malloc(bytes + align + sizeof(void *));
  if (raw == NULL) rt_fail("the state heap is exhausted: the request was refused by the system", bytes, 0);
  user = ((uintptr_t)raw + sizeof(void *) + align - 1) & ~(uintptr_t)(align - 1);
  ((void **)user)[-1] = raw;
  return (void *)user;
}

typedef struct rt_chunk {
  struct rt_chunk *next;
  size_t size; /* bytes of data after the 64-byte header */
  _Atomic size_t used;
} rt_chunk;

#define RT_CHUNK_BYTES ((size_t)1 << 20)
static rt_chunk *volatile rt_step_head;

static rt_chunk *rt_chunk_new(size_t size) {
  rt_chunk *c = (rt_chunk *)rt_block(size + 64, 64);
  c->next = NULL;
  c->size = size;
  atomic_store_explicit(&c->used, 0, memory_order_relaxed);
  return c;
}

static void *rt_step_alloc(size_t bytes, size_t align) {
  if (align < 16) align = 16;
  if ((align & (align - 1)) != 0) rt_fail("an invalid alignment", align, 0);
  for (;;) {
    rt_chunk *c = rt_step_head;
    if (c != NULL) {
      uintptr_t base = (uintptr_t)c + 64;
      size_t used = atomic_load_explicit(&c->used, memory_order_acquire);
      uintptr_t at = (base + used + align - 1) & ~(uintptr_t)(align - 1);
      size_t end = (size_t)(at - base) + bytes;
      if (end <= c->size) {
        if (atomic_compare_exchange_weak_explicit(&c->used, &used, end, memory_order_acq_rel, memory_order_relaxed))
          return (void *)at;
        continue;
      }
    }
    rt_lock_take();
    if (rt_step_head == c) {
      size_t want = bytes + align;
      rt_chunk *n = rt_chunk_new(want > RT_CHUNK_BYTES ? want : RT_CHUNK_BYTES);
      n->next = c;
      rt_step_head = n;
    }
    rt_lock_drop();
  }
}

/* The block a request of `bytes` gets: its capacity is a function of the byte count alone, so a grow whose old and new counts
 * give one capacity is answered in place (nyn's `append` grows a buffer by one element at a time; without this every
 * append would copy).  State heap: 16-byte steps to 64, then four classes per power of two to 64 KiB, then 64 KiB-page
 * multiples in half-power-of-two steps; step arena: a power of two of at least 16. */
static size_t rt_class(size_t bytes, nyn_arena_kind kind) {
  size_t p, step;
  if (bytes <= 16) return 16;
  p = (size_t)1 << (63 - __builtin_clzll((unsigned long long)(bytes - 1)));
  if (kind == NYN_ARENA_STEP) return p << 1 >= bytes ? p << 1 : bytes;
  if (bytes <= 64) return (bytes + 15) & ~(size_t)15;
  if (bytes <= 65536) { step = p / 4; return (bytes + step - 1) / step * step; }
  step = p / 2;
  { size_t c = (bytes + step - 1) / step * step; return (c + 65535) & ~(size_t)65535; }
}

void *nyn_buffer_alloc(size_t bytes, size_t align, nyn_arena_kind arena_kind) {
  void *p;
  if (arena_kind != NYN_ARENA_STEP && arena_kind != NYN_ARENA_STATE) rt_fail("an invalid arena", (uint64_t)arena_kind, 0);
  if (bytes == 0) return NULL;
  atomic_fetch_add_explicit(&rt_allocs[arena_kind], 1, memory_order_relaxed);
  bytes = rt_class(bytes, arena_kind);
  if (arena_kind == NYN_ARENA_STEP) return rt_step_alloc(bytes, align);
  {
    uint64_t live = atomic_fetch_add_explicit(&rt_state_live, bytes, memory_order_relaxed) + bytes, high;
    if (rt_state_cap != 0 && live > rt_state_cap)
      rt_fail("the state heap is exhausted: the request passes --heap-cap", bytes, rt_state_cap);
    high = atomic_load_explicit(&rt_state_high, memory_order_relaxed);
    while (live > high && !atomic_compare_exchange_weak_explicit(&rt_state_high, &high, live, memory_order_relaxed, memory_order_relaxed)) {}
  }
  p = rt_block(bytes, align);
  return p;
}

void nyn_buffer_release(void *ptr, size_t bytes, nyn_arena_kind arena_kind) {
  if (ptr == NULL) return;
  if (arena_kind != NYN_ARENA_STEP && arena_kind != NYN_ARENA_STATE) rt_fail("an invalid arena", (uint64_t)arena_kind, 0);
  atomic_fetch_add_explicit(&rt_releases[arena_kind], 1, memory_order_relaxed);
  if (arena_kind == NYN_ARENA_STEP) return;
  atomic_fetch_sub_explicit(&rt_state_live, rt_class(bytes, arena_kind), memory_order_relaxed);
  free(((void **)ptr)[-1]);
}

void *nyn_buffer_grow(void *ptr, size_t old_bytes, size_t new_bytes, size_t align, nyn_arena_kind arena_kind) {
  void *p;
  if (ptr != NULL && old_bytes != 0 && rt_class(new_bytes, arena_kind) == rt_class(old_bytes, arena_kind)) return ptr;
  p = nyn_buffer_alloc(new_bytes, align, arena_kind);
  if (ptr != NULL) {
    if (p != NULL) memcpy(p, ptr, old_bytes < new_bytes ? old_bytes : new_bytes);
    nyn_buffer_release(ptr, old_bytes, arena_kind);
  }
  return p;
}

void *nyn_buffer_concat(const void *first, size_t first_bytes, const void *second, size_t second_bytes, size_t align,
                        nyn_arena_kind arena_kind) {
  uint8_t *p = (uint8_t *)nyn_buffer_alloc(first_bytes + second_bytes, align, arena_kind);
  if (p == NULL) return NULL;
  if (first_bytes != 0) memcpy(p, first, first_bytes);
  if (second_bytes != 0) memcpy(p + first_bytes, second, second_bytes);
  return p;
}

void nyn_arena_reset_step(void) {
  rt_chunk *c = rt_step_head, *keep = NULL;
  while (c != NULL) {
    rt_chunk *next = c->next;
    if (keep == NULL && c->size == RT_CHUNK_BYTES) keep = c; else free(((void **)c)[-1]);
    c = next;
  }
  if (keep != NULL) { keep->next = NULL; atomic_store_explicit(&keep->used, 0, memory_order_relaxed); }
  rt_step_head = keep;
}

/* ---- a guard that failed, and string comparison ---- */

void nyn_trap(int32_t check, const nyn_trap_site *site, uint64_t subject, uint64_t bound) {
  (void)site;
  fflush(stdout);
  fprintf(stderr, "nyn: a guard failed: check %d, subject %llu, bound %llu\n", (int)check, (unsigned long long)subject,
          (unsigned long long)bound);
  fflush(stderr);
  abort();
}

int32_t nyn_str_compare(const uint8_t *first, size_t first_length, const uint8_t *second, size_t second_length) {
  size_t shorter = first_length < second_length ? first_length : second_length;
  int ordered = shorter == 0 ? 0 : memcmp(first, second, shorter);
  if (ordered != 0) return ordered < 0 ? -1 : 1;
  if (first_length == second_length) return 0;
  return first_length < second_length ? -1 : 1;
}

/* ---- the C math: the entries of ucrtbase.dll, resolved once at first use ---- */

typedef void (*rt_proc)(void);
static _Atomic(void *) rt_crt_module;

NX_CRT static rt_proc rt_crt_entry(_Atomic(rt_proc) *slot, const char *name) {
  rt_proc proc = atomic_load_explicit(slot, memory_order_acquire);
  if (proc == NULL) {
    void *module = atomic_load_explicit(&rt_crt_module, memory_order_acquire);
    if (module == NULL) {
      module = (void *)LoadLibraryW(L"ucrtbase.dll");
      if (module == NULL) rt_fail("the C math entry is unavailable: ucrtbase.dll could not be loaded", 0, 0);
      atomic_store_explicit(&rt_crt_module, module, memory_order_release);
    }
    proc = (rt_proc)GetProcAddress((HMODULE)module, name);
    if (proc == NULL) rt_fail("the C math entry is unavailable: ucrtbase.dll does not export it", 0, 0);
    atomic_store_explicit(slot, proc, memory_order_release);
  }
  return proc;
}
#define RT_CRT_F32_1(fn) \
  NX_CRT float nyn_crt_##fn(float a) { static _Atomic(rt_proc) slot; return ((float (*)(float))rt_crt_entry(&slot, #fn))(a); }
#define RT_CRT_F32_2(fn) \
  NX_CRT float nyn_crt_##fn(float a, float b) { static _Atomic(rt_proc) slot; return ((float (*)(float, float))rt_crt_entry(&slot, #fn))(a, b); }
#define RT_CRT_F64_1(fn) \
  NX_CRT double nyn_crt_##fn(double a) { static _Atomic(rt_proc) slot; return ((double (*)(double))rt_crt_entry(&slot, #fn))(a); }
#define RT_CRT_F64_2(fn) \
  NX_CRT double nyn_crt_##fn(double a, double b) { static _Atomic(rt_proc) slot; return ((double (*)(double, double))rt_crt_entry(&slot, #fn))(a, b); }
RT_CRT_F32_1(sqrtf) RT_CRT_F32_1(sinf) RT_CRT_F32_1(cosf) RT_CRT_F32_1(floorf) RT_CRT_F32_1(expf) RT_CRT_F32_1(exp2f)
RT_CRT_F32_1(logf) RT_CRT_F32_1(acosf) RT_CRT_F32_1(asinf) RT_CRT_F32_1(tanf) RT_CRT_F32_2(atan2f) RT_CRT_F32_2(powf)
RT_CRT_F64_1(sqrt) RT_CRT_F64_1(sin) RT_CRT_F64_1(cos) RT_CRT_F64_1(asin) RT_CRT_F64_1(exp) RT_CRT_F64_1(exp2)
RT_CRT_F64_1(log) RT_CRT_F64_1(acos) RT_CRT_F64_1(atan) RT_CRT_F64_1(tan) RT_CRT_F64_2(atan2) RT_CRT_F64_2(pow)
RT_CRT_F64_2(fmod)

/* ---- the work executor: a pool of workers and the one entry that runs a parallel operation ---- */

typedef void (*rt_chunk_fn)(const void *block, uint64_t lo, uint64_t hi);
typedef struct { void *state; } rt_work_handle;
typedef struct {
  SRWLOCK lock;
  CONDITION_VARIABLE wake, done;
  HANDLE *threads;
  uint32_t workers;
  uint64_t epoch;
  int quit;
  rt_chunk_fn chunk;
  const void *block;
  uint64_t lanes, grain;
  unsigned csr;
  _Atomic uint64_t cursor;
  uint32_t pending;
} rt_pool;

static rt_work_handle rt_handle;
static _Atomic int rt_busy;
static long long rt_workers_cfg = -1; /* --workers N: N background workers (0: none); -1: not given */
static unsigned long long rt_threads_cfg = 0; /* --threads N: participants in all; 0: every logical processor */

static void rt_claim(rt_chunk_fn chunk, const void *block, _Atomic uint64_t *cursor, uint64_t lanes, uint64_t grain) {
  for (;;) {
    uint64_t lo = atomic_fetch_add_explicit(cursor, grain, memory_order_relaxed), hi;
    if (lo >= lanes) break;
    hi = lo + grain < lanes ? lo + grain : lanes;
    chunk(block, lo, hi);
  }
}

NX_WORK static DWORD WINAPI rt_worker(LPVOID arg) {
  rt_pool *pool = (rt_pool *)arg;
  uint64_t seen = 0;
  for (;;) {
    rt_chunk_fn chunk;
    const void *block;
    uint64_t lanes, grain;
    unsigned csr;
    AcquireSRWLockExclusive(&pool->lock);
    while (pool->epoch == seen && !pool->quit) SleepConditionVariableSRW(&pool->wake, &pool->lock, INFINITE, 0);
    if (pool->quit) { ReleaseSRWLockExclusive(&pool->lock); return 0; }
    seen = pool->epoch;
    chunk = pool->chunk; block = pool->block; lanes = pool->lanes; grain = pool->grain; csr = pool->csr;
    ReleaseSRWLockExclusive(&pool->lock);
    _mm_setcsr(csr);
    rt_claim(chunk, block, &pool->cursor, lanes, grain);
    AcquireSRWLockExclusive(&pool->lock);
    pool->pending -= 1;
    if (pool->pending == 0) WakeAllConditionVariable(&pool->done);
    ReleaseSRWLockExclusive(&pool->lock);
  }
}

NX_WORK static uint32_t rt_processors(void) {
  DWORD n = GetActiveProcessorCount(0xFFFF);
  return n == 0 ? 1u : (uint32_t)n;
}

NX_WORK static rt_pool *rt_pool_open(uint32_t workers) {
  rt_pool *pool = (rt_pool *)calloc(1, sizeof(rt_pool));
  uint32_t i;
  if (pool == NULL) return NULL;
  InitializeSRWLock(&pool->lock);
  InitializeConditionVariable(&pool->wake);
  InitializeConditionVariable(&pool->done);
  pool->threads = (HANDLE *)calloc(workers, sizeof(HANDLE));
  if (pool->threads == NULL) { free(pool); return NULL; }
  for (i = 0; i < workers; i += 1) {
    pool->threads[i] = CreateThread(NULL, (SIZE_T)32 << 20, rt_worker, pool, 0x00010000 /* stack size is a reservation */, NULL);
    if (pool->threads[i] == NULL) break;
  }
  pool->workers = i;
  return pool;
}

NX_WORK static void rt_pool_run(rt_pool *pool, rt_chunk_fn chunk, const void *block, uint64_t lanes, uint64_t grain) {
  AcquireSRWLockExclusive(&pool->lock);
  pool->chunk = chunk; pool->block = block; pool->lanes = lanes; pool->grain = grain; pool->csr = _mm_getcsr();
  atomic_store_explicit(&pool->cursor, 0, memory_order_relaxed);
  pool->pending = pool->workers;
  pool->epoch += 1;
  ReleaseSRWLockExclusive(&pool->lock);
  WakeAllConditionVariable(&pool->wake);
  rt_claim(chunk, block, &pool->cursor, lanes, grain);
  AcquireSRWLockExclusive(&pool->lock);
  while (pool->pending != 0) SleepConditionVariableSRW(&pool->done, &pool->lock, INFINITE, 0);
  ReleaseSRWLockExclusive(&pool->lock);
}

NX_WORK static void rt_pool_close(rt_pool *pool) {
  uint32_t i;
  AcquireSRWLockExclusive(&pool->lock);
  pool->quit = 1;
  ReleaseSRWLockExclusive(&pool->lock);
  WakeAllConditionVariable(&pool->wake);
  for (i = 0; i < pool->workers; i += 1) { WaitForSingleObject(pool->threads[i], INFINITE); CloseHandle(pool->threads[i]); }
  free(pool->threads);
  free(pool);
}

void *nyn_work_pool_current(void) { return rt_workers_cfg == 0 ? NULL : &rt_handle; }

void nyn_work_dispatch(void *handle, rt_chunk_fn chunk, const void *block, uint64_t lanes, uint64_t grain_multiple) {
  rt_work_handle *h = (rt_work_handle *)handle;
  rt_pool *pool;
  uint64_t parts, grain;
  uint32_t workers;
  if (chunk == NULL) rt_fail("a dispatch with no chunk function", 0, 0);
  if (lanes == 0) return;
  /* no pool, or a dispatch from inside a lane of the running one: every lane runs here, in order (the steps are pure) */
  if (h == NULL || atomic_exchange_explicit(&rt_busy, 1, memory_order_acquire) != 0) { chunk(block, 0, lanes); return; }
  if (grain_multiple == 0) grain_multiple = 1;
  pool = (rt_pool *)h->state;
  if (pool == NULL) {
    workers = rt_workers_cfg >= 0 ? (uint32_t)rt_workers_cfg : (rt_threads_cfg != 0 ? (uint32_t)(rt_threads_cfg - 1) : rt_processors() - 1);
    parts = (uint64_t)workers + 1;
    grain = (lanes + parts * 8 - 1) / (parts * 8);
    grain = (grain + grain_multiple - 1) / grain_multiple * grain_multiple;
    if (workers == 0 || grain >= lanes) {
      atomic_store_explicit(&rt_busy, 0, memory_order_release);
      chunk(block, 0, lanes);
      return;
    }
    pool = rt_pool_open(workers);
    h->state = pool;
    if (pool == NULL || pool->workers == 0) {
      atomic_store_explicit(&rt_busy, 0, memory_order_release);
      chunk(block, 0, lanes);
      return;
    }
  }
  parts = (uint64_t)pool->workers + 1;
  grain = (lanes + parts * 8 - 1) / (parts * 8);
  grain = (grain + grain_multiple - 1) / grain_multiple * grain_multiple;
  NTEL_BEGIN_ARG(NT_WDISP, lanes);
  if (grain >= lanes) chunk(block, 0, lanes); else rt_pool_run(pool, chunk, block, lanes, grain);
  NTEL_END(NT_WDISP);
  atomic_store_explicit(&rt_busy, 0, memory_order_release);
}

/* ---- the host loop ---- */

NX_CLOCK static uint64_t rt_now_ns(void) {
  LARGE_INTEGER count, frequency;
  uint64_t seconds, remainder;
  if (!QueryPerformanceCounter(&count) || !QueryPerformanceFrequency(&frequency) || frequency.QuadPart <= 0 || count.QuadPart < 0) return 0;
  seconds = (uint64_t)count.QuadPart / (uint64_t)frequency.QuadPart;
  remainder = (uint64_t)count.QuadPart % (uint64_t)frequency.QuadPart;
  return seconds * 1000000000u + (remainder * 1000000000u) / (uint64_t)frequency.QuadPart;
}

static uint8_t rt_state_a[NYN_PROGRAM_STATE_CAPACITY] __attribute__((aligned(16)));
static uint8_t rt_state_b[NYN_PROGRAM_STATE_CAPACITY] __attribute__((aligned(16)));
static nyn_program_batch rt_commands;
static nyn_program_batch rt_events;

static uint64_t rt_get_u64(const uint8_t *p) {
  uint64_t v = 0;
  unsigned i;
  for (i = 0; i < 8; i += 1) v |= (uint64_t)p[i] << (8 * i);
  return v;
}
static void rt_put_u64(uint8_t *p, uint64_t v) {
  unsigned i;
  for (i = 0; i < 8; i += 1) p[i] = (uint8_t)(v >> (8 * i));
}

/* Releases the storage a command batch hands to the host (NYN_PROGRAM_FAMILY_OWNED): the block's address and length. */
void nyn_program_release_owned(const nyn_program_batch *batch) {
  uint32_t i;
  for (i = 0; i < batch->count; i += 1) {
    const nyn_program_record *r = &batch->records[i];
    if (r->family != NYN_PROGRAM_FAMILY_OWNED) continue;
    if (r->payload_length != 16 || (uint64_t)r->payload_offset + 16 > batch->byte_count) {
      fputs("nyn: a host-owned storage record is malformed\n", stderr);
      exit(2);
    }
    nyn_buffer_release((void *)(uintptr_t)rt_get_u64(batch->bytes + r->payload_offset),
                       (size_t)rt_get_u64(batch->bytes + r->payload_offset + 8), NYN_ARENA_STATE);
  }
}

static int rt_dispatch(const nyn_program_batch *commands, int32_t *status) {
  uint32_t i;
  int stopped = 0;
  if (commands->reserved != 0) {
    fprintf(stderr, "nyn: %u command(s) this program asks for are not encoded by the host wire yet, or do not fit one batch; nothing was performed\n",
            (unsigned)commands->reserved);
    *status = 1;
    nyn_program_release_owned(commands);
    return 1;
  }
  nyn_program_dispatch(commands);
  nyn_program_release_owned(commands);
  for (i = 0; i < commands->count && !stopped; i += 1) {
    const nyn_program_record *r = &commands->records[i];
    if (r->family == NYN_PROGRAM_FAMILY_STOP && r->kind == NYN_PROGRAM_KIND_EXIT) {
      stopped = 1;
      *status = 0;
      if (r->payload_length >= 4 && (uint64_t)r->payload_offset + 4 <= commands->byte_count) {
        const uint8_t *p = commands->bytes + r->payload_offset;
        *status = (int32_t)((uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24);
      }
    }
  }
  return stopped;
}

static const struct { const char *name; int values; int supported; } rt_option_table[] = {
  {"--ticks", 1, 1}, {"--fixed-step", 1, 1}, {"--heap-cap", 1, 1}, {"--workers", 1, 1}, {"--threads", 1, 1},
  {"--events", 1, 0}, {"--replay", 1, 0}, {"--record", 1, 0}, {"--restore", 1, 0}, {"--input-script", 1, 0},
  {"--record-input", 1, 0}, {"--snapshot-at", 2, 0}, {"--frame-report", 1, 0}, {"--frame-report-skip", 1, 0},
};
#define RT_OPTIONS (sizeof rt_option_table / sizeof rt_option_table[0])

static int rt_count(const char *text, unsigned long long least, unsigned long long *value) {
  char *end = NULL;
  if (text[0] == '-' || text[0] == '+') return 0;
  *value = strtoull(text, &end, 10);
  return end != text && *end == '\0' && *value <= 0xFFFFFFFFull && *value >= least;
}

int main(int argc, char **argv) {
  nyn_str *args = (nyn_str *)malloc((size_t)(argc + 1) * sizeof(nyn_str));
  size_t nargs = 0;
  unsigned long long ticks = 0, fixed_ns = 0, heap_mib = 0, tick = 0, step = 0, workers = 0, threads = 0;
  int ticks_given = 0, fixed_given = 0, heap_given = 0, workers_given = 0, index;
  uint8_t *state_in = rt_state_a, *state_out = rt_state_b;
  int32_t status = 0;
  int stopped;
  uint64_t reference_ns = 0;
  const char *env;
  if (args == NULL) { fputs("nyn: could not allocate the argument vector\n", stderr); return 1; }
  if (argc > 0) { args[0].data = (const uint8_t *)argv[0]; args[0].length = strlen(argv[0]); nargs = 1; }
  for (index = 1; index < argc; index += 1) {
    size_t e;
    int is_option = 0;
    for (e = 0; e < RT_OPTIONS; e += 1) {
      if (strcmp(argv[index], rt_option_table[e].name) != 0) continue;
      is_option = 1;
      if (!rt_option_table[e].supported) {
        fprintf(stderr, "nyn: %s is not supported by this host (a file tool is run with --ticks)\n", argv[index]);
        return 2;
      }
      if (index + rt_option_table[e].values >= argc) { fprintf(stderr, "nyn: %s takes a value\n", argv[index]); return 2; }
      if (e == 0) {
        char *end = NULL;
        ticks = strtoull(argv[index + 1], &end, 10);
        if (end == argv[index + 1] || *end != '\0') { fputs("nyn: --ticks takes a count\n", stderr); return 2; }
        ticks_given = 1;
      } else if (e == 1) {
        fixed_ns = strtoull(argv[index + 1], NULL, 10); fixed_given = 1;
      } else if (e == 2) {
        heap_mib = strtoull(argv[index + 1], NULL, 10);
        if (heap_mib == 0 || heap_mib > (SIZE_MAX >> 20)) { fputs("nyn: --heap-cap takes a size in MiB from 1\n", stderr); return 2; }
        heap_given = 1;
      } else if (e == 3) {
        if (!rt_count(argv[index + 1], 0, &workers)) { fputs("nyn: --workers takes a count\n", stderr); return 2; }
        workers_given = 1;
      } else if (e == 4) {
        if (!rt_count(argv[index + 1], 1, &threads)) { fputs("nyn: --threads takes a count from 1\n", stderr); return 2; }
      }
      index += rt_option_table[e].values;
      break;
    }
    if (!is_option) { args[nargs].data = (const uint8_t *)argv[index]; args[nargs].length = strlen(argv[index]); nargs += 1; }
  }
  if (!workers_given) {
    env = getenv("NYN_THREADS");
    if (threads == 0 && env != NULL && env[0] != '\0' && !rt_count(env, 1, &threads)) { fputs("nyn: NYN_THREADS takes a count from 1\n", stderr); return 2; }
    rt_threads_cfg = threads;
  } else {
    rt_workers_cfg = (long long)workers;
  }
  if (!ticks_given) { fputs("nyn: a program needs --ticks N\n", stderr); return 2; }
  rt_state_cap = heap_given ? (uint64_t)heap_mib << 20 : 0;
  rt_commands.count = 0; rt_commands.reserved = 0; rt_commands.byte_count = 0;
  nyn_program_preload();
  fx_init(); /* the authority is installed (the switches are admitted) before telemetry opens its file */
  NTEL_BOOT();
  NTEL_BEGIN(NT_PINIT);
  nyn_program_init(state_in, &rt_commands, args, nargs);
  NTEL_END(NT_PINIT);
  stopped = rt_dispatch(&rt_commands, &status);
  if (!fixed_given) reference_ns = rt_now_ns();
  while (!stopped && tick < ticks) {
    uint64_t delta = fixed_ns;
    uint8_t *swap;
    if (!fixed_given) { uint64_t now = rt_now_ns(); delta = now >= reference_ns ? now - reference_ns : 0; reference_ns = now; }
    rt_events.count = 0; rt_events.reserved = 0; rt_events.byte_count = 16;
    rt_put_u64(rt_events.bytes, delta);
    rt_put_u64(rt_events.bytes + 8, tick);
    rt_events.records[0].family = NYN_PROGRAM_FAMILY_TIME;
    rt_events.records[0].kind = NYN_PROGRAM_KIND_TICK;
    rt_events.records[0].identity = 0;
    rt_events.records[0].payload_offset = 0;
    rt_events.records[0].payload_length = 16;
    rt_events.count = 1;
    tick += 1;
    nyn_program_take_results(&rt_events);
    NTEL_BEGIN_ARG(NT_PSTEP, step);
    nyn_program_step(state_in, &rt_events, rt_events.count, state_out, &rt_commands);
    NTEL_END(NT_PSTEP);
    step += 1;
    swap = state_in; state_in = state_out; state_out = swap;
    stopped = rt_dispatch(&rt_commands, &status);
    NTEL_COUNT(NT_C_HEAPKIB, (uint32_t)(atomic_load_explicit(&rt_state_live, memory_order_relaxed) >> 10));
    nyn_arena_reset_step();
  }
  if (rt_handle.state != NULL) { rt_pool_close((rt_pool *)rt_handle.state); rt_handle.state = NULL; }
  free(args);
  return (int)status;
}
