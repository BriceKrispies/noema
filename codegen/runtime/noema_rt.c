/*
 * noema_rt.c: the C runtime of the Noema C backend (WG-6274, Codegen.Backend).
 *
 * Compiled before the generated program (codegen/Codegen/Backend/Lower.lean) with the pinned
 * MinGW gcc, flags -O2 -fwrapv -fno-strict-aliasing -ffp-contract=off -std=gnu11.
 *
 * Values are pointers to heap objects (no collector: a run allocates and never frees).  The
 * generated code only calls the `nrt_*` functions below; a primitive `P` is `nrt_p_P`.  The
 * numeric parameters of a primitive are the codes of the Noema constructors, in declaration order:
 *   IntOp (Noema.Core.Num): add 0, sub 1, mul 2, addChecked 3, subChecked 4, mulChecked 5,
 *     div 6, rem 7, and 8, or 9, xor 10, shl 11, shr 12;  IntUnOp: not 0, neg 1;
 *   NumCmp: eq 0, ne 1, lt 2, le 3, gt 4, ge 5;  IntWidth: u8 0, u16 1, u32 2, u64 3, i32 4, i64 5;
 *   FloatOp: add 0, sub 1, mul 2, div 3, min 4, max 5;  FloatUnOp: neg 0, abs 1, sqrt 2;
 *   FloatWidth: f32 0, f64 1;  memory scalars of bytesGet/bytesSet: the int widths 0..5, f32 6, f64 7.
 * A failing primitive prints the `failed` outcome and exits with 10; a stuck run prints `stuck`
 * and exits with 11; a denied host request exits with 12 and a host error with 13
 * (Noema.Backend.RunOutcome.exitCode).  The outcome line is preceded by a newline and is the last
 * line of stdout (NoemaShell.Rt.runMain).
 *
 * Effects (WG-6274): the run's authority plan is installed by the program's prologue
 * (`nrt_auth_cap`, `nrt_auth_comp`): the effective authority of the run, `effective requested
 * permitted granted`, computed by the backend's adapter.  `nrt_perform` decides each request
 * as `Noema.Authority.authorize` does (`isHostOp`, `Kind.ofOp`, `subjectOf` with the path
 * normalisation of `Noema.Authority.parsePath`, then the coverage test of `Policy.allows`), and
 * executes an allowed request as `NoemaShell.Rt.execHost` does, under the `--fs-root` directory.
 * Network and tool kinds are refused by the backend and never reach the runtime.
 *
 * Window and input (WG-6286): the kinds 14 to 21 (host.window.* and host.input.*) are decided here by
 * their argument shape and performed by the window executor, codegen/runtime/noema_win.c, which the
 * build appends to this file (the runtime text is this file followed by noema_win.c). Their
 * placement, DPI and capture policy is Noema code, not C. A stale window handle is a host error.
 *
 * Every primitive of the kernel is implemented except `callForeign`; the network and tool effects
 * are refused by the backend (codegen adapter `NoemaTests.CBackend.refusedOps`).
 */
#define _CRT_RAND_S
/* WG-6428: the executor's functions are the only code that may call the operating system.  They are
 * placed in the section ".nxexec" (and never inlined into the program), which is how the byte-level
 * check of the produced executable (`noema-pecheck`, policy c-backend) tells executor code from program
 * and runtime code: only code in that section may reference the file, window and process functions of
 * the OS.  A function that needs the OS and is not marked is refused by the check. */
#ifndef NX_EXEC
#define NX_EXEC __attribute__((section(".nxexec"), noinline))
#endif
/* the broker (noema_broker.c, WG-6429) is built into this translation unit and calls the runtime directly */
#define NOEMA_RT_C 1
/* WG-6472: telemetry.  A unit built with `#define NOEMA_TEL 1` has `noema_tel.c` as the text before this file, which
 * defines the span and counter macros; any other unit gets them empty, so it is what it was. */
#ifndef NOEMA_TEL
#define NTEL_BEGIN(n) ((void)0)
#define NTEL_END(n) ((void)0)
#define NTEL_BEGIN_ARG(n, a) ((void)0)
#define NTEL_END_ARG(n, a) ((void)0)
#define NTEL_COUNT(n, v) ((void)0)
#define NTEL_ENABLED() 0
#define NTEL_READ_W(path, off, len) ((void)0)
#define NTEL_READ_KEY(key, label, off, len) ((void)0)
#define NTEL_BOOT() ((void)0)
#endif

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <inttypes.h>
#include <math.h>
#include <time.h>
#include <errno.h>
#include <sys/stat.h>
#ifdef _WIN32
#include <io.h>
#include <fcntl.h>
#include <sys/types.h>
#endif

/* The end of a program's run.  A batch build (`NRT_BATCH`, WG-6324) runs several programs in one
 * process: an outcome then leaves the running program by a long jump to the batch's dispatcher, which
 * records the exit code and runs the next program; a single program ends the process as before. */
#ifdef NRT_BATCH
#include <setjmp.h>
static jmp_buf nrt_case_jb;
static int nrt_case_code;
static void nrt_exit(int code) { nrt_case_code = code; longjmp(nrt_case_jb, 1); }
#else
static void nrt_exit(int code) { exit(code); }
#endif

typedef uint8_t *V;
#define NRT_INL static inline __attribute__((always_inline))

enum { K_LIT = 1, K_STR = 2, K_BYTES = 3, K_CON = 4, K_CLO = 5, K_CELL = 6, K_ARR = 7 };
/* literal kinds (the codes of the generated `nrt_mk_bits`, and 1..3 for the rest) */
enum { LK_INT = 1, LK_BOOL = 2, LK_UNIT = 3, LK_U8 = 4, LK_U16 = 5, LK_U32 = 6, LK_U64 = 7,
       LK_I32 = 8, LK_I64 = 9, LK_F32 = 10, LK_F64 = 11, LK_BIG = 12,
       /* WG-6416: i8, i16, the 128-bit integers (low word in n2, high word in p) and the Unicode scalar */
       LK_I8 = 13, LK_I16 = 14, LK_U128 = 15, LK_I128 = 16, LK_CHAR = 17 };

typedef unsigned __int128 U128;
typedef __int128 I128;

typedef struct Obj {
  uint64_t kind;
  uint64_t n1;  /* LIT: literal kind; STR/BYTES/ARR: length; CON: tag; CLO: function index */
  uint64_t n2;  /* LIT: bit pattern; CON: field count; ARR: capacity */
  uint8_t *p;   /* STR/BYTES: bytes; CON: fields (V array); CLO: code; CELL: head; ARR: items */
  uint8_t *q;   /* CON: type name (NUL-terminated); CLO: environment; CELL: tail */
} Obj;

/* An integer that fits 63 bits is an immediate: the value, shifted left once, with the low bit set (every
 * heap object is 8-aligned, so no object has it).  `O(v)` of an immediate is a decoded view of it (a literal
 * integer object) in a small ring of scratch objects, so code that reads a value through `O` needs no
 * special case; it is read-only, and a view lives until eight more views are made. */
static Obj o_ring[8];
static unsigned o_ring_ix;
static inline Obj *O(V v) {
  if (((uintptr_t)v & 1) == 0) return (Obj *)v;
  Obj *o = &o_ring[o_ring_ix++ & 7];
  o->kind = 1; o->n1 = 1; o->n2 = (uint64_t)((int64_t)(intptr_t)v >> 1); o->p = NULL; o->q = NULL;
  return o;
}
#define IS_IMM(v) (((uintptr_t)(v) & 1) != 0)
#define IMM_OF(x) ((V)(uintptr_t)(((uint64_t)(x) << 1) | 1))
static inline int64_t SV(V v) { return IS_IMM(v) ? (int64_t)(intptr_t)v >> 1 : (int64_t)O(v)->n2; }
#define IMM_FITS(x) ((x) >= -((int64_t)1 << 62) && (x) < ((int64_t)1 << 62))

static void die(const char *m) { fprintf(stderr, "noema runtime: %s\n", m); nrt_exit(70); }

/* ---- memory: a conservative mark-and-sweep collector ----
 * Every value, and every block a value points to, is allocated here.  The roots are the registers and
 * the stack of the main thread (scanned from the current frame up to the outermost one,
 * nrt_stack_base) and the cells registered with nrt_root.  A word that points into an allocated block,
 * at its start or inside it, keeps the block.  Nothing moves, so the generated code needs no support.
 * Collection runs when the bytes allocated since the last one pass max(256 MiB, live bytes); the
 * decoder of the run-time input runs with collection inhibited (its partial values are not roots). */
#include <setjmp.h>
#ifdef _WIN32
#include <malloc.h>
#endif

#ifndef NRT_GC_FACTOR
#define NRT_GC_FACTOR 1
#endif
#ifndef NRT_GC_BYTES
#define NRT_GC_BYTES ((size_t)256 << 20)
#endif
#define GC_CHUNK ((size_t)1 << 20)
#define GC_MAXSMALL 16384
#define GC_NCLASS 96

typedef struct GcChunk {
  uint8_t *base;
  size_t esz, n;
  size_t fresh;           /* slots from here on were never handed out: they are not on the free list */
  uint64_t inv;
  uint8_t *alloc, *mark;
  void *free;
  int cls;
  struct GcChunk *next_cls;
} GcChunk;
typedef struct { uint8_t *p; size_t n; uint8_t mark; } GcLarge;
typedef struct { uintptr_t p; size_t n; } GcItem;

static GcChunk **gc_chunks;
static size_t gc_nchunks, gc_capchunks;
static GcChunk *gc_class_chunks[GC_NCLASS];
static size_t gc_csize[GC_NCLASS];
static unsigned char gc_cls_of[GC_MAXSMALL / 8 + 1];
static GcLarge *gc_large;
static size_t gc_nlarge, gc_caplarge;
static uintptr_t gc_lo = UINTPTR_MAX, gc_hi = 0;
static GcItem *gc_stk;
static size_t gc_nstk, gc_capstk;
/* the collection threshold between collections is at least gc_base bytes; a batch run may lower it
 * (the collector's stress run, WG-6324) before its first program */
static size_t gc_base = NRT_GC_BYTES;
static size_t gc_since = 0, gc_threshold = NRT_GC_BYTES, gc_live = 0;
static int gc_inhibit = 0, gc_ready = 0;
static uintptr_t nrt_stack_base = 0;
static V *gc_roots[64];
static size_t gc_nroots = 0;

/* cells of literal values made once and kept (any number of them) */
static V **gc_dyn;
static size_t gc_ndyn, gc_capdyn;
static void nrt_root_dyn(V *cell) {
  if (gc_ndyn == gc_capdyn) {
    gc_capdyn = gc_capdyn ? 2 * gc_capdyn : 256;
    gc_dyn = (V **)realloc(gc_dyn, gc_capdyn * sizeof(V *));
    if (gc_dyn == NULL) die("out of memory");
  }
  gc_dyn[gc_ndyn++] = cell;
}

/* a V variable that is a root for the whole run (static storage the stack scan does not see) */
void nrt_root(V *cell) {
  if (gc_nroots == 64) die("too many roots");
  gc_roots[gc_nroots++] = cell;
}

/* With NOEMA_RT_STATS set in the environment, the process reports on standard error at exit how
 * much the collector kept alive after its collections, the memory it held then, the deepest stack
 * a collection met, and the memory it held at exit. */
static size_t st_ncoll = 0, st_peak_live = 0, st_peak_fp = 0, st_peak_stack = 0;
static size_t gc_footprint(void) {
  size_t fp = gc_nchunks * GC_CHUNK, i;
  for (i = 0; i < gc_nlarge; i++) fp += gc_large[i].n;
  return fp;
}
#ifdef NRT_ALLOC_STATS
static unsigned long long as_n[16], as_b[16];
#define AS_NOTE(k, bytes) (as_n[k]++, as_b[k] += (bytes))
#else
#define AS_NOTE(k, bytes) ((void)0)
#endif
static void gc_stats_report(void) {
#ifdef NRT_ALLOC_STATS
  { static const char *nm[] = {"obj","clo","con","arr-data","bytes","other","","","k0","lit","str","bytes","con","clo","cell","arr"}; int i;
    for (i = 0; i < 16; i++) fprintf(stderr, "ALLOC %-9s count=%llu bytes=%llu\n", nm[i], as_n[i], as_b[i]); }
#endif
  fprintf(stderr, "NRT-STATS collections=%llu peak_live_bytes=%llu peak_footprint_bytes=%llu peak_stack_bytes=%llu exit_footprint_bytes=%llu\n",
          (unsigned long long)st_ncoll, (unsigned long long)st_peak_live,
          (unsigned long long)st_peak_fp, (unsigned long long)st_peak_stack,
          (unsigned long long)gc_footprint());
}
static void gc_stats_note(uintptr_t stack) {
  size_t fp = gc_footprint();
  st_ncoll++;
  if (gc_live > st_peak_live) st_peak_live = gc_live;
  if (fp > st_peak_fp) st_peak_fp = fp;
  if (stack > st_peak_stack) st_peak_stack = stack;
}

static void gc_setup(void) {
#ifdef NRT_ALLOC_STATS
  atexit(gc_stats_report);
#else
  if (getenv("NOEMA_RT_STATS") != NULL) atexit(gc_stats_report);
#endif
  static const size_t extra[] = { 640, 768, 896, 1024, 1280, 1536, 1792, 2048, 2560, 3072, 3584, 4096,
                                  5120, 6144, 7168, 8192, 10240, 12288, 14336, 16384 };
  size_t cls = 0, g, k;
  for (g = 1; g <= 64; g++) gc_csize[cls++] = 8 * g;
  for (g = 0; g < sizeof extra / sizeof extra[0]; g++) gc_csize[cls++] = extra[g];
  for (g = 1; g <= GC_MAXSMALL / 8; g++) {
    k = 0;
    while (gc_csize[k] < 8 * g) k++;
    gc_cls_of[g] = (unsigned char)k;
  }
  gc_ready = 1;
}

static GcChunk *gc_new_chunk(size_t cls) {
  GcChunk *c = (GcChunk *)calloc(1, sizeof(GcChunk));
  uint8_t *b;
  size_t i, k;
  if (c == NULL) die("out of memory");
  /* chunks are found by address through the sorted table, so they need no alignment beyond malloc's:
   * an aligned allocation of a megabyte at a megabyte boundary costs two (the Windows heap pads it) */
  b = (uint8_t *)malloc(GC_CHUNK);
  if (b == NULL) die("out of memory");
  c->base = b;
  c->esz = gc_csize[cls];
  c->inv = ((uint64_t)1 << 32) / c->esz + 1; /* (offset * inv) >> 32 is offset / esz for offsets below 2^20 */
  c->n = GC_CHUNK / c->esz;
  c->cls = (int)cls;
  c->alloc = (uint8_t *)calloc(c->n, 1);
  c->mark = (uint8_t *)calloc(c->n, 1);
  if (c->alloc == NULL || c->mark == NULL) die("out of memory");
  c->free = NULL;
  c->fresh = 0;
  (void)i;
  if (gc_nchunks == gc_capchunks) {
    gc_capchunks = gc_capchunks ? 2 * gc_capchunks : 64;
    gc_chunks = (GcChunk **)realloc(gc_chunks, gc_capchunks * sizeof(GcChunk *));
    if (gc_chunks == NULL) die("out of memory");
  }
  k = gc_nchunks;
  while (k > 0 && gc_chunks[k - 1]->base > b) { gc_chunks[k] = gc_chunks[k - 1]; k--; }
  gc_chunks[k] = c;
  gc_nchunks++;
  if ((uintptr_t)b < gc_lo) gc_lo = (uintptr_t)b;
  if ((uintptr_t)b + GC_CHUNK > gc_hi) gc_hi = (uintptr_t)b + GC_CHUNK;
  c->next_cls = gc_class_chunks[cls];
  gc_class_chunks[cls] = c;
  return c;
}

static GcChunk *gc_find_chunk(uintptr_t a) {
  size_t lo = 0, hi = gc_nchunks;
  while (lo < hi) {
    size_t mid = (lo + hi) / 2;
    if ((uintptr_t)gc_chunks[mid]->base <= a) lo = mid + 1; else hi = mid;
  }
  if (lo == 0) return NULL;
  if (a < (uintptr_t)gc_chunks[lo - 1]->base + GC_CHUNK) return gc_chunks[lo - 1];
  return NULL;
}

static void *gc_alloc_large(size_t n) {
  uint8_t *p = (uint8_t *)calloc(1, n);
  size_t k;
  if (p == NULL) die("out of memory");
  if (gc_nlarge == gc_caplarge) {
    gc_caplarge = gc_caplarge ? 2 * gc_caplarge : 64;
    gc_large = (GcLarge *)realloc(gc_large, gc_caplarge * sizeof(GcLarge));
    if (gc_large == NULL) die("out of memory");
  }
  k = gc_nlarge;
  while (k > 0 && (uintptr_t)gc_large[k - 1].p > (uintptr_t)p) { gc_large[k] = gc_large[k - 1]; k--; }
  gc_large[k].p = p;
  gc_large[k].n = n;
  gc_large[k].mark = 0;
  gc_nlarge++;
  if ((uintptr_t)p < gc_lo) gc_lo = (uintptr_t)p;
  if ((uintptr_t)p + n > gc_hi) gc_hi = (uintptr_t)p + n;
  gc_since += n;
  return p;
}

static void gc_mark_word(uintptr_t w) {
  GcChunk *c;
  if (w < gc_lo || w >= gc_hi) return;
  c = gc_find_chunk(w);
  if (c != NULL) {
    size_t idx = (w - (uintptr_t)c->base) / c->esz;
    if (idx < c->n && c->alloc[idx] && !c->mark[idx]) {
      c->mark[idx] = 1;
      if (gc_nstk == gc_capstk) {
        gc_capstk = gc_capstk ? 2 * gc_capstk : 4096;
        gc_stk = (GcItem *)realloc(gc_stk, gc_capstk * sizeof(GcItem));
        if (gc_stk == NULL) die("out of memory");
      }
      gc_stk[gc_nstk].p = (uintptr_t)(c->base + idx * c->esz);
      gc_stk[gc_nstk].n = c->esz;
      gc_nstk++;
    }
    return;
  }
  if (gc_nlarge > 0) {
    size_t lo = 0, hi = gc_nlarge;
    while (lo < hi) {
      size_t mid = (lo + hi) / 2;
      if ((uintptr_t)gc_large[mid].p <= w) lo = mid + 1; else hi = mid;
    }
    if (lo > 0) {
      GcLarge *L = &gc_large[lo - 1];
      if (w < (uintptr_t)L->p + L->n && !L->mark) {
        L->mark = 1;
        if (gc_nstk == gc_capstk) {
          gc_capstk = gc_capstk ? 2 * gc_capstk : 4096;
          gc_stk = (GcItem *)realloc(gc_stk, gc_capstk * sizeof(GcItem));
          if (gc_stk == NULL) die("out of memory");
        }
        gc_stk[gc_nstk].p = (uintptr_t)L->p;
        gc_stk[gc_nstk].n = L->n;
        gc_nstk++;
      }
    }
  }
}

static void gc_drain(void) {
  while (gc_nstk > 0) {
    GcItem it = gc_stk[--gc_nstk];
    size_t off;
    for (off = 0; off + 8 <= it.n; off += 8) gc_mark_word(*(uintptr_t *)(it.p + off));
  }
}

static void gc_sweep(void) {
  size_t cls, k, i;
  for (cls = 0; cls < GC_NCLASS; cls++) gc_class_chunks[cls] = NULL;
  gc_live = 0;
  for (k = 0; k < gc_nchunks; k++) {
    GcChunk *c = gc_chunks[k];
    c->free = NULL;
    for (i = c->fresh; i > 0; i--) {
      size_t j = i - 1;
      uint8_t *slot = c->base + j * c->esz;
      if (c->alloc[j] && c->mark[j]) {
        c->mark[j] = 0;
        gc_live += c->esz;
        continue;
      }
      c->alloc[j] = 0;
      *(void **)slot = c->free;
      c->free = slot;
    }
    if (c->free != NULL || c->fresh < c->n) {
      c->next_cls = gc_class_chunks[c->cls];
      gc_class_chunks[c->cls] = c;
    }
  }
  k = 0;
  for (i = 0; i < gc_nlarge; i++) {
    if (gc_large[i].mark) {
      gc_large[i].mark = 0;
      gc_live += gc_large[i].n;
      gc_large[k++] = gc_large[i];
    } else {
      free(gc_large[i].p);
    }
  }
  gc_nlarge = k;
}

static void gc_collect(void) {
  jmp_buf jb;
  volatile uintptr_t here = 0;
  uintptr_t lo, a;
  size_t r;
  NTEL_BEGIN(NT_GCCOLL);
  NTEL_BEGIN(NT_GCMARK);
  setjmp(jb);
  lo = (uintptr_t)&here;
  if ((uintptr_t)&jb < lo) lo = (uintptr_t)&jb;
  for (a = lo & ~(uintptr_t)7; a < nrt_stack_base; a += 8) gc_mark_word(*(uintptr_t *)a);
  for (r = 0; r < gc_nroots; r++) gc_mark_word((uintptr_t)*gc_roots[r]);
  for (r = 0; r < gc_ndyn; r++) gc_mark_word((uintptr_t)*gc_dyn[r]);
  gc_drain();
  NTEL_END_ARG(NT_GCMARK, (nrt_stack_base - lo) / 1024);
  NTEL_BEGIN(NT_GCSWEEP);
  gc_sweep();
  NTEL_END(NT_GCSWEEP);
  NTEL_COUNT(NT_C_GCALLOC, gc_since / 1024);
  gc_since = 0;
  gc_threshold = NRT_GC_FACTOR * gc_live > gc_base ? NRT_GC_FACTOR * gc_live : gc_base;
  gc_stats_note(nrt_stack_base - lo);
  NTEL_COUNT(NT_C_GCLIVE, gc_live / 1024);
  NTEL_COUNT(NT_C_GCFOOT, gc_footprint() / 1024);
  NTEL_END(NT_GCCOLL);
}

/* zeroed memory of n bytes in the collected heap */
#ifdef NRT_BUMP
static uint8_t *bump_p, *bump_e;
static void *gc_alloc(size_t n) {
  void *r;
  if (n == 0) n = 1;
  n = (n + 15) & ~(size_t)15;
  if (bump_p == NULL) { bump_p = (uint8_t *)calloc((size_t)2 << 30, 1); bump_e = bump_p + ((size_t)2 << 30); if (bump_p == NULL) die("bump"); }
  if (bump_p + n > bump_e) die("bump exhausted");
  r = bump_p; bump_p += n; return r;
}
#else
static void *gc_alloc(size_t n) {
  size_t cls;
  GcChunk *c;
  uint8_t *p;
  size_t idx;
  if (!gc_ready) gc_setup();
  if (!gc_inhibit && gc_since >= gc_threshold) gc_collect();
  AS_NOTE(5, n);
  if (n == 0) n = 1;
  if (n > GC_MAXSMALL) return gc_alloc_large(n);
  cls = gc_cls_of[(n + 7) / 8];
  c = gc_class_chunks[cls];
  while (c != NULL && c->free == NULL && c->fresh >= c->n) {
    c = c->next_cls;
    gc_class_chunks[cls] = c;
  }
  if (c == NULL) c = gc_new_chunk(cls);
  if (c->free != NULL) {
    p = (uint8_t *)c->free;
    c->free = *(void **)p;
    idx = (size_t)(((uint64_t)(p - c->base) * c->inv) >> 32);
  } else {
    idx = c->fresh++;
    p = c->base + idx * c->esz;
  }
  c->alloc[idx] = 1;
  if (c->esz <= 64) {
    uint64_t *w = (uint64_t *)p;
    size_t k = c->esz / 8;
    while (k > 0) { k--; w[k] = 0; }
  } else memset(p, 0, c->esz);
  gc_since += c->esz;
  return p;
}

#endif
static V obj(uint64_t kind) {
  Obj *o = (Obj *)gc_alloc(sizeof(Obj));
  AS_NOTE(8 + (int)kind, 0);
  if (o == NULL) die("out of memory");
  o->kind = kind;
  return (V)o;
}

/* ---- outcomes ---- */

static void json_raw(const uint8_t *s, uint64_t n) {
  static const char hex[] = "0123456789abcdef";
  for (uint64_t i = 0; i < n; i++) {
    uint8_t c = s[i];
    if (c == '"') fputs("\\\"", stdout);
    else if (c == '\\') fputs("\\\\", stdout);
    else if (c == '\n') fputs("\\n", stdout);
    else if (c == '\r') fputs("\\r", stdout);
    else if (c == '\t') fputs("\\t", stdout);
    else if (c < 0x20) { putchar('\\'); putchar('u'); putchar('0'); putchar('0');
      putchar(hex[c / 16]); putchar(hex[c % 16]); }
    else putchar(c);
  }
}

static void json_bytes(const uint8_t *s, uint64_t n) {
  putchar('"');
  json_raw(s, n);
  putchar('"');
}

static void outcome_failed(const uint8_t *m, uint64_t n) {
  fputs("\n{\"outcome\":\"failed\",\"message\":", stdout);
  json_bytes(m, n);
  fputs("}\n", stdout);
  nrt_exit(10);
}

static void outcome_stuck(const char *why) {
  fputs("\n{\"outcome\":\"stuck\",\"reason\":", stdout);
  json_bytes((const uint8_t *)why, strlen(why));
  fputs("}\n", stdout);
  nrt_exit(11);
}

static void failp(const char *m) { outcome_failed((const uint8_t *)m, strlen(m)); }

/* a denied request: `authority denied: <reason>` (RunOutcome.denied) */
static void outcome_denied(const uint8_t *op, uint64_t n, const uint8_t *reason, uint64_t rn) {
  fputs("\n{\"outcome\":\"denied\",\"op\":", stdout);
  json_bytes(op, n);
  fputs(",\"message\":\"authority denied: ", stdout);
  json_raw(reason, rn);
  fputs("\"}\n", stdout);
  nrt_exit(12);
}

static void outcome_hosterr(const uint8_t *op, uint64_t n, const char *msg) {
  fputs("\n{\"outcome\":\"host-error\",\"op\":", stdout);
  json_bytes(op, n);
  fputs(",\"message\":", stdout);
  json_bytes((const uint8_t *)msg, strlen(msg));
  fputs("}\n", stdout);
  nrt_exit(13);
}

/* ---- printing values (the wire format of Noema.Api.encLit and Noema.Backend.encIRValue) ---- */

NRT_INL V *arr_items(V a);
static void print_value(V v);

/* the 128-bit pattern of a u128 / i128 literal: the low word in n2, the high word in p */
static U128 lit128(V v) { return ((U128)(uint64_t)(uintptr_t)O(v)->p << 64) | (U128)O(v)->n2; }
/* decimal text of a 128-bit pattern, as a signed value when `sg` (buffer of at least 41 bytes) */
static char *u128_dec(U128 x, int sg, char *buf) {
  char tmp[48];
  int n = 0, neg = 0, i = 0;
  if (sg && (I128)x < 0) { neg = 1; x = (U128)0 - x; }
  if (x == 0) tmp[n++] = '0';
  while (x != 0) { tmp[n++] = (char)('0' + (int)(x % 10)); x /= 10; }
  if (neg) buf[i++] = '-';
  while (n > 0) buf[i++] = tmp[--n];
  buf[i] = 0;
  return buf;
}

static char *bg_dec_of(V v, uint64_t *len);

static const uint8_t *bytesof(V v, uint64_t *n);

static void print_value(V v) {
  Obj *o = O(v);
  switch (o->kind) {
    case K_LIT:
      switch (o->n1) {
        case LK_INT: printf("{\"int\":%" PRId64 "}", (int64_t)o->n2); break;
        case LK_BIG: { uint64_t n; char *d = bg_dec_of(v, &n); printf("{\"int\":%s}", d); free(d); break; }
        case LK_BOOL: fputs(o->n2 ? "{\"bool\":true}" : "{\"bool\":false}", stdout); break;
        case LK_UNIT: fputs("{\"unit\":null}", stdout); break;
        case LK_U8: printf("{\"u8\":%" PRIu64 "}", o->n2); break;
        case LK_U16: printf("{\"u16\":%" PRIu64 "}", o->n2); break;
        case LK_U32: printf("{\"u32\":%" PRIu64 "}", o->n2); break;
        case LK_U64: printf("{\"u64\":%" PRIu64 "}", o->n2); break;
        case LK_I32: printf("{\"i32\":%" PRId64 "}", (int64_t)(int32_t)(uint32_t)o->n2); break;
        case LK_I64: printf("{\"i64\":%" PRId64 "}", (int64_t)o->n2); break;
        case LK_F32: printf("{\"f32bits\":%" PRIu64 "}", o->n2); break;
        case LK_F64: printf("{\"f64bits\":%" PRIu64 "}", o->n2); break;
        case LK_I8: printf("{\"i8\":%" PRId64 "}", (int64_t)(int8_t)(uint8_t)o->n2); break;
        case LK_I16: printf("{\"i16\":%" PRId64 "}", (int64_t)(int16_t)(uint16_t)o->n2); break;
        case LK_U128: { char b[48]; fputs("{\"u128\":", stdout); fputs(u128_dec(lit128(v), 0, b), stdout); fputs("}", stdout); break; }
        case LK_I128: { char b[48]; fputs("{\"i128\":", stdout); fputs(u128_dec(lit128(v), 1, b), stdout); fputs("}", stdout); break; }
        case LK_CHAR: printf("{\"char\":%" PRIu64 "}", o->n2); break;
        default: die("print: literal kind");
      }
      break;
    case K_STR:
      fputs("{\"str\":", stdout); json_bytes(o->p, o->n1); fputs("}", stdout);
      break;
    case K_BYTES: {
      static const char hex[] = "0123456789abcdef";
      fputs("{\"bytes\":\"", stdout);
      { uint64_t bn; const uint8_t *bp = bytesof(v, &bn); for (uint64_t i = 0; i < bn; i++) { putchar(hex[bp[i] / 16]); putchar(hex[bp[i] % 16]); } }
      fputs("\"}", stdout);
      break;
    }
    case K_CON: {
      V *fs = (V *)o->p;
      fputs("{\"con\":", stdout); json_bytes(o->q, strlen((const char *)o->q));
      printf(",\"tag\":%" PRIu64 ",\"fields\":[", o->n1);
      for (uint64_t i = 0; i < o->n2; i++) {
        if (i) putchar(',');
        print_value(fs[i]);
      }
      fputs("]}", stdout);
      break;
    }
    case K_CLO:
      printf("{\"clo\":%" PRIu64 ",\"env\":[]}", o->n1);
      break;
    case K_ARR: {
      V *xs = arr_items(v);
      fputs("{\"array\":[", stdout);
      for (uint64_t i = 0; i < o->n1; i++) {
        if (i) putchar(',');
        print_value(xs[i]);
      }
      fputs("]}", stdout);
      break;
    }
    default: die("print: object kind");
  }
}

/* ---- literals ---- */

/* booleans and unit are shared, outside the collected heap; integers that fit 63 bits are immediates */
static Obj bool_objs[2] = { { K_LIT, LK_BOOL, 0, NULL, NULL }, { K_LIT, LK_BOOL, 1, NULL, NULL } };
static Obj unit_obj = { K_LIT, LK_UNIT, 0, NULL, NULL };
NRT_INL V nrt_mk_int(int64_t v) {
  V r;
  if (IMM_FITS(v)) return IMM_OF(v);
  r = obj(K_LIT); O(r)->n1 = LK_INT; O(r)->n2 = (uint64_t)v; return r;
}
NRT_INL V nrt_mk_bool(uint8_t b) { return (V)&bool_objs[b ? 1 : 0]; }
NRT_INL V nrt_mk_unit(void) { return (V)&unit_obj; }
V nrt_mk_bits(uint64_t kind, uint64_t bits) { V r = obj(K_LIT); O(r)->n1 = kind; O(r)->n2 = bits; return r; }
/* a 128-bit integer literal: low word, high word */
V nrt_mk_wide(uint64_t kind, uint64_t lo, uint64_t hi) {
  V r = obj(K_LIT); O(r)->n1 = kind; O(r)->n2 = lo; O(r)->p = (uint8_t *)(uintptr_t)hi; return r;
}
/* the literals of a program site are made once: its cell keeps the value */
static V lit_keep(uint8_t *cell, V v) { *(V *)cell = v; nrt_root_dyn((V *)cell); return v; }
V nrt_lit_wide(uint8_t *cell, uint64_t kind, uint64_t lo, uint64_t hi) {
  return *(V *)cell != NULL ? *(V *)cell : lit_keep(cell, nrt_mk_wide(kind, lo, hi));
}
V nrt_lit_bits(uint8_t *cell, uint64_t kind, uint64_t bits) {
  return *(V *)cell != NULL ? *(V *)cell : lit_keep(cell, nrt_mk_bits(kind, bits));
}
V nrt_mk_str(const uint8_t *b, uint64_t n) { V r = obj(K_STR); O(r)->n1 = n; O(r)->p = (uint8_t *)b; return r; }
/* ---- byte arrays: versions of one buffer (rerooting) ----
 * The newest version of a buffer owns it: its cell is a root, whose data is the buffer.  A set makes a new
 * root for the new version and turns the old version's cell into a difference from it (the bytes the set
 * overwrote).  A linear use (each version used once, as a loop does) costs O(bytes written) per set.
 * Reading an older version moves the root to it, replaying the differences on the way. */
typedef struct BCell {
  uint64_t diff;          /* 0: root (data is the buffer); 1: a difference */
  uint8_t *data;          /* root only */
  uint64_t idx, k;        /* difference: bytes [idx, idx + k) of the buffer differ ... */
  uint8_t saved[16];      /* ... and these are the bytes of this version there */
  struct BCell *next;     /* difference: the version it is relative to */
} BCell;
#define BC(v) ((BCell *)O(v)->q)

static void bytes_reroot(BCell *c) {
  BCell *cur = c, **path;
  uint64_t len = 0, i;
  while (cur->diff) { len++; cur = cur->next; }
  if (len == 0) return;
  path = (BCell **)malloc(len * sizeof(BCell *));
  if (path == NULL) die("out of memory");
  cur = c;
  for (i = 0; i < len; i++) { path[i] = cur; cur = cur->next; }
  for (i = len; i > 0; i--) {
    BCell *d = path[i - 1], *n = d->next;
    uint8_t *D = n->data;
    uint8_t tmp[16];
    memcpy(tmp, D + d->idx, (size_t)d->k);
    memcpy(D + d->idx, d->saved, (size_t)d->k);
    memcpy(n->saved, tmp, (size_t)d->k);
    n->diff = 1;
    n->idx = d->idx;
    n->k = d->k;
    n->next = d;
    n->data = NULL;
    d->diff = 0;
    d->data = D;
  }
  free(path);
}
static V bytes_new(uint8_t *data, uint64_t n) {
  V r = obj(K_BYTES);
  BCell *c = (BCell *)gc_alloc(sizeof(BCell));
  c->diff = 0;
  c->data = data;
  O(r)->n1 = n;
  O(r)->q = (uint8_t *)c;
  return r;
}
V nrt_mk_bytes(const uint8_t *b, uint64_t n) { return bytes_new((uint8_t *)b, n); }
V nrt_lit_str(uint8_t *cell, const uint8_t *b, uint64_t n) {
  return *(V *)cell != NULL ? *(V *)cell : lit_keep(cell, nrt_mk_str(b, n));
}
V nrt_lit_bytes(uint8_t *cell, const uint8_t *b, uint64_t n) {
  return *(V *)cell != NULL ? *(V *)cell : lit_keep(cell, nrt_mk_bytes(b, n));
}

/* ---- closures, constructors (WG-6448) ----
 * A closure holds exactly the values its body reads.  Its object: n1 is the function index, n2 the number of
 * captured values, p the code of the generic entry f(arg, self), and q a payload that follows the object:
 * [0] the code of the direct entry (the generic entry for a function of one argument), [1] its arity n, then the
 * captured values.  The direct entry takes the n arguments and then the closure itself.  Closures that capture
 * nothing, and constructors without fields, are made once per site outside the collected heap (they point to
 * nothing the collector must keep). */
#define CLO_PAYLOAD_WORDS 2
#define CLO_P(c) ((uint64_t *)O(c)->q)

static V clo_make(uint64_t idx, uint8_t *code, uint64_t arity, uint8_t *coden, uint64_t n, int permanent) {
  size_t sz = sizeof(Obj) + (CLO_PAYLOAD_WORDS + n) * sizeof(uint64_t);
  V r = permanent ? (V)calloc(1, sz) : (V)gc_alloc(sz);
  AS_NOTE(1, sz);
  if (r == NULL) die("out of memory");
  O(r)->kind = K_CLO; O(r)->n1 = idx; O(r)->n2 = n; O(r)->p = code;
  O(r)->q = (uint8_t *)r + sizeof(Obj);
  CLO_P(r)[0] = (uint64_t)(uintptr_t)coden; CLO_P(r)[1] = arity;
  return r;
}
/* a closure with no captured values, made once in the cell */
V nrt_clo0(uint8_t *cell, uint64_t idx, uint8_t *code) {
  V *c = (V *)cell;
  if (*c == NULL) *c = clo_make(idx, code, 1, code, 0, 1);
  return *c;
}
/* the function value of a global function (arity `arity`, direct entry `coden`), made once in the cell */
V nrt_cloc(uint8_t *cell, uint64_t idx, uint8_t *code, uint64_t arity, uint8_t *coden) {
  V *c = (V *)cell;
  if (*c == NULL) *c = clo_make(idx, code, arity, coden, 0, 1);
  return *c;
}
V nrt_cloN(uint64_t idx, uint8_t *code, uint64_t n, V *caps) {
  V r = clo_make(idx, code, 1, code, n, 0);
  for (uint64_t i = 0; i < n; i++) CLO_P(r)[CLO_PAYLOAD_WORDS + i] = (uint64_t)(uintptr_t)caps[i];
  return r;
}
#define nrt_cap(self, k) ((V)(uintptr_t)CLO_P(self)[CLO_PAYLOAD_WORDS + (k)])

/* Tail calls (WG-6454).  A call in tail position of a known function with the function's arity is a jump
 * (a loop for one function, a dispatching function for a cycle).  A tail call of a function value is a
 * pending call: the caller returns the sentinel NRT_TC with the callee and its arguments set aside, and
 * whoever wants the value (`nrt_res`) runs it, again and again while the result is the sentinel, so the stack
 * does not grow with the chain of tail calls.  Every place that calls generated code for its value
 * wraps the call in `nrt_res`; the generated functions and the `nrt_apply<k>` return the sentinel as is. */
static Obj tc_obj;
#define NRT_TC ((V)&tc_obj)
static V tc_f, tc_a[4];
static int tc_n;
static V nrt_apply1(V f, V x);
static V nrt_apply2(V f, V a, V b);
static V nrt_apply3(V f, V a, V b, V c);
static V nrt_apply4(V f, V a, V b, V c, V d);
static V nrt_tc_run(void) {
  for (;;) {
    V f = tc_f, a0 = tc_a[0], a1 = tc_a[1], a2 = tc_a[2], a3 = tc_a[3];
    int n = tc_n;
    V r;
    tc_f = NULL; tc_a[0] = tc_a[1] = tc_a[2] = tc_a[3] = NULL;
    r = n == 1 ? nrt_apply1(f, a0) : n == 2 ? nrt_apply2(f, a0, a1) : n == 3 ? nrt_apply3(f, a0, a1, a2) : nrt_apply4(f, a0, a1, a2, a3);
    if (r != NRT_TC) return r;
  }
}
static inline V nrt_res(V r) { return __builtin_expect(r == NRT_TC, 0) ? nrt_tc_run() : r; }
V nrt_tail1(V f, V a) { tc_f = f; tc_a[0] = a; tc_n = 1; return NRT_TC; }
V nrt_tail2(V f, V a, V b) { tc_f = f; tc_a[0] = a; tc_a[1] = b; tc_n = 2; return NRT_TC; }
V nrt_tail3(V f, V a, V b, V c) { tc_f = f; tc_a[0] = a; tc_a[1] = b; tc_a[2] = c; tc_n = 3; return NRT_TC; }
V nrt_tail4(V f, V a, V b, V c, V d) { tc_f = f; tc_a[0] = a; tc_a[1] = b; tc_a[2] = c; tc_a[3] = d; tc_n = 4; return NRT_TC; }

/* The stack: running out of it is the outcome `exhausted`, not a crash.  Generated functions that can recurse
 * compare their frame with `nrt_stack_limit`, which is the main thread's stack (the reserve in the image
 * header) less a margin for the runtime's own frames; 0 means unchecked (a library host's thread). */
static uintptr_t nrt_stack_limit = 0;
static void nrt_stack_overflow(void) {
  nrt_stack_limit = 0;
  fputs("\n{\"outcome\":\"exhausted\"}\n", stdout);
  nrt_exit(14);
}
#define nrt_stack_check() do { if (__builtin_expect((uintptr_t)__builtin_frame_address(0) < nrt_stack_limit, 0)) nrt_stack_overflow(); } while (0)
#define NRT_STACK_MARGIN ((uintptr_t)192 << 10)
#ifdef _WIN32
extern char __ImageBase;
static void nrt_stack_init(void) {
  uint32_t lfanew = *(uint32_t *)(&__ImageBase + 0x3c);
  uint64_t reserve = *(uint64_t *)(&__ImageBase + lfanew + 24 + 72); /* OptionalHeader.SizeOfStackReserve */
  if (reserve > 2 * NRT_STACK_MARGIN && nrt_stack_base > reserve) nrt_stack_limit = nrt_stack_base - (uintptr_t)reserve + NRT_STACK_MARGIN;
}
#else
static void nrt_stack_init(void) {}
#endif

/* application: a closure whose arity equals the number of arguments is entered directly */
static V nrt_apply1(V f, V x) {
  if (O(f)->kind != K_CLO) { outcome_stuck("application of a non-function"); return NULL; }
  return ((V (*)(V, V))(void *)O(f)->p)(x, f);
}
static V nrt_apply2(V f, V a, V b) {
  if (O(f)->kind == K_CLO && CLO_P(f)[1] == 2) return ((V (*)(V, V, V))(uintptr_t)CLO_P(f)[0])(a, b, f);
  return nrt_apply1(nrt_res(nrt_apply1(f, a)), b);
}
static V nrt_apply3(V f, V a, V b, V c) {
  if (O(f)->kind == K_CLO) {
    uint64_t ar = CLO_P(f)[1];
    if (ar == 3) return ((V (*)(V, V, V, V))(uintptr_t)CLO_P(f)[0])(a, b, c, f);
    if (ar == 2) return nrt_apply1(nrt_res(((V (*)(V, V, V))(uintptr_t)CLO_P(f)[0])(a, b, f)), c);
  }
  return nrt_apply1(nrt_res(nrt_apply1(nrt_res(nrt_apply1(f, a)), b)), c);
}
static V nrt_apply4(V f, V a, V b, V c, V d) {
  if (O(f)->kind == K_CLO) {
    uint64_t ar = CLO_P(f)[1];
    if (ar == 4) return ((V (*)(V, V, V, V, V))(uintptr_t)CLO_P(f)[0])(a, b, c, d, f);
    if (ar == 3) return nrt_apply1(nrt_res(((V (*)(V, V, V, V))(uintptr_t)CLO_P(f)[0])(a, b, c, f)), d);
    if (ar == 2) return nrt_apply2(nrt_res(((V (*)(V, V, V))(uintptr_t)CLO_P(f)[0])(a, b, f)), c, d);
  }
  return nrt_apply1(nrt_res(nrt_apply1(nrt_res(nrt_apply1(nrt_res(nrt_apply1(f, a)), b)), c)), d);
}
V nrt_unbound(void) { outcome_stuck("unbound variable"); return NULL; }

/* a constructor object: its fields follow it */
static V con_make(uint64_t tag, const uint8_t *tyname, uint64_t n, int permanent) {
  size_t sz = sizeof(Obj) + n * sizeof(V);
  V r = permanent ? (V)calloc(1, sz) : (V)gc_alloc(sz);
  AS_NOTE(2, sz);
  if (r == NULL) die("out of memory");
  O(r)->kind = K_CON; O(r)->n1 = tag; O(r)->n2 = n; O(r)->p = (uint8_t *)r + sizeof(Obj);
  O(r)->q = (uint8_t *)tyname;
  return r;
}
V nrt_con0(uint8_t *cell, uint64_t tag, const uint8_t *tyname) {
  V *c = (V *)cell;
  if (*c == NULL) *c = con_make(tag, tyname, 0, 1);
  return *c;
}
V nrt_con1(uint64_t tag, const uint8_t *ty, V a) {
  V r = con_make(tag, ty, 1, 0); ((V *)O(r)->p)[0] = a; return r;
}
V nrt_con2(uint64_t tag, const uint8_t *ty, V a, V b) {
  V r = con_make(tag, ty, 2, 0); V *f = (V *)O(r)->p; f[0] = a; f[1] = b; return r;
}
V nrt_con3(uint64_t tag, const uint8_t *ty, V a, V b, V c) {
  V r = con_make(tag, ty, 3, 0); V *f = (V *)O(r)->p; f[0] = a; f[1] = b; f[2] = c; return r;
}
V nrt_con4(uint64_t tag, const uint8_t *ty, V a, V b, V c, V d) {
  V r = con_make(tag, ty, 4, 0); V *f = (V *)O(r)->p; f[0] = a; f[1] = b; f[2] = c; f[3] = d; return r;
}
V nrt_con(uint64_t tag, const uint8_t *tyname, uint64_t n, V *fields) {
  V r = con_make(tag, tyname, n, 0);
  for (uint64_t i = 0; i < n; i++) ((V *)O(r)->p)[i] = fields[i];
  return r;
}
#define nrt_fld(v, i) (((V *)O(v)->p)[i])

NRT_INL uint64_t nrt_tag(V v) {
  if (O(v)->kind != K_CON) outcome_stuck("case on a non-constructor");
  return O(v)->n1;
}
/* the alternative the program was compiled for takes `n` fields: so does the value */
NRT_INL void nrt_arity(V v, uint64_t n) {
  if (O(v)->kind != K_CON) outcome_stuck("case on a non-constructor");
  if (O(v)->n2 != n) outcome_stuck("case on a constructor whose field count the program's types do not declare");
}

NRT_INL uint8_t nrt_truth(V v) {
  if (O(v)->kind != K_LIT || O(v)->n1 != LK_BOOL) outcome_stuck("condition is not a boolean");
  return (uint8_t)O(v)->n2;
}

void nrt_stuck_code(uint64_t code) {
  if (code == 1) outcome_stuck("missing case alternative");
  outcome_stuck("runtime error");
}

V nrt_fail(const uint8_t *m, uint64_t n) { outcome_failed(m, n); return NULL; }

/* ---- unbounded integers (the kernel's `int`) ----
 * An int within 64 bits is an LK_INT literal (n2 is its value).  Any other is an LK_BIG literal: n2
 * is the sign (1 when negative) and p points to a Limbs block: the limb count, then the 32-bit
 * magnitude limbs, little-endian, with no leading zero limb.  An int that fits 64 bits is always
 * LK_INT, so equal values have one representation. */
typedef struct { uint64_t n; uint32_t d[]; } Limbs;
typedef struct { int neg; uint64_t n; uint32_t *d; } Bg;   /* sign and magnitude d[0..n) */

static Bg bg_alloc(uint64_t n, int neg) {
  Bg r;
  r.neg = neg;
  r.n = n;
  r.d = (uint32_t *)calloc(n ? n : 1, sizeof(uint32_t));
  if (r.d == NULL) die("out of memory");
  return r;
}
static void bg_trim(Bg *a) {
  while (a->n > 0 && a->d[a->n - 1] == 0) a->n--;
  if (a->n == 0) a->neg = 0;
}
static Bg bg_zero(void) { return bg_alloc(0, 0); }
static Bg bg_u64(uint64_t m, int neg) {
  Bg r = bg_alloc(2, neg);
  r.d[0] = (uint32_t)m;
  r.d[1] = (uint32_t)(m >> 32);
  bg_trim(&r);
  return r;
}
static Bg bg_i64(int64_t x) {
  return x < 0 ? bg_u64((uint64_t)0 - (uint64_t)x, 1) : bg_u64((uint64_t)x, 0);
}
static Bg bg_i128(__int128 x) {
  int neg = x < 0;
  unsigned __int128 m = neg ? (unsigned __int128)0 - (unsigned __int128)x : (unsigned __int128)x;
  Bg r = bg_alloc(4, neg);
  for (int i = 0; i < 4; i++) { r.d[i] = (uint32_t)m; m >>= 32; }
  bg_trim(&r);
  return r;
}
/* the magnitude's low 64 bits */
static uint64_t bg_mag64(Bg a) {
  return (a.n > 0 ? (uint64_t)a.d[0] : 0) | (a.n > 1 ? (uint64_t)a.d[1] << 32 : 0);
}
/* a value within 2^64 in magnitude, as a 128-bit integer */
static __int128 bg_to128(Bg a) {
  __int128 x = (__int128)bg_mag64(a);
  return a.neg ? -x : x;
}

/* a view of an int value (shares the limbs of a big value: never mutated) */
static Bg bg_of(V v) {
  Obj *o = O(v);
  Bg r;
  if (o->kind != K_LIT) outcome_stuck("primitive applied to a non-literal");
  if (o->n1 == LK_INT) return bg_i64((int64_t)o->n2);
  if (o->n1 != LK_BIG) outcome_stuck("primitive applied to a non-literal");
  r.neg = (int)o->n2;
  r.n = ((Limbs *)o->p)->n;
  r.d = ((Limbs *)o->p)->d;
  return r;
}
/* the value as an int: LK_INT when it fits 64 bits, else a fresh LK_BIG */
static V bg_v(Bg a) {
  uint64_t m;
  Limbs *L;
  V r;
  bg_trim(&a);
  if (a.n <= 2) {
    m = bg_mag64(a);
    if (!a.neg && m <= (uint64_t)INT64_MAX) return nrt_mk_int((int64_t)m);
    if (a.neg && m <= (uint64_t)INT64_MAX + 1) return nrt_mk_int(-(int64_t)(m - 1) - 1);
  }
  L = (Limbs *)gc_alloc(sizeof(Limbs) + a.n * sizeof(uint32_t));
  if (L == NULL) die("out of memory");
  L->n = a.n;
  if (a.n) memcpy(L->d, a.d, a.n * sizeof(uint32_t));
  r = obj(K_LIT);
  O(r)->n1 = LK_BIG;
  O(r)->n2 = a.neg ? 1 : 0;
  O(r)->p = (uint8_t *)L;
  return r;
}

static int mag_cmp(const uint32_t *a, uint64_t na, const uint32_t *b, uint64_t nb) {
  if (na != nb) return na < nb ? -1 : 1;
  for (uint64_t i = na; i > 0; i--)
    if (a[i - 1] != b[i - 1]) return a[i - 1] < b[i - 1] ? -1 : 1;
  return 0;
}
static Bg mag_add(Bg a, Bg b) {
  uint64_t n = (a.n > b.n ? a.n : b.n) + 1;
  Bg r = bg_alloc(n, 0);
  uint64_t carry = 0;
  for (uint64_t i = 0; i < n; i++) {
    uint64_t s = carry + (i < a.n ? a.d[i] : 0) + (i < b.n ? b.d[i] : 0);
    r.d[i] = (uint32_t)s;
    carry = s >> 32;
  }
  bg_trim(&r);
  return r;
}
/* a - b for magnitudes with a >= b */
static Bg mag_sub(Bg a, Bg b) {
  Bg r = bg_alloc(a.n, 0);
  uint64_t br = 0;
  for (uint64_t i = 0; i < a.n; i++) {
    uint64_t x = a.d[i], y = (i < b.n ? (uint64_t)b.d[i] : 0) + br;
    if (x >= y) { r.d[i] = (uint32_t)(x - y); br = 0; }
    else { r.d[i] = (uint32_t)(x + ((uint64_t)1 << 32) - y); br = 1; }
  }
  bg_trim(&r);
  return r;
}
static Bg mag_mul(Bg a, Bg b) {
  Bg r;
  if (a.n == 0 || b.n == 0) return bg_zero();
  r = bg_alloc(a.n + b.n, 0);
  for (uint64_t i = 0; i < a.n; i++) {
    uint64_t carry = 0;
    for (uint64_t j = 0; j < b.n; j++) {
      uint64_t t = (uint64_t)a.d[i] * b.d[j] + r.d[i + j] + carry;
      r.d[i + j] = (uint32_t)t;
      carry = t >> 32;
    }
    r.d[i + b.n] = (uint32_t)carry;
  }
  bg_trim(&r);
  return r;
}
static Bg mag_shl(Bg a, uint64_t k) {
  uint64_t w = k / 32;
  unsigned s = (unsigned)(k % 32);
  Bg r;
  if (a.n == 0) return bg_zero();
  r = bg_alloc(a.n + w + 1, 0);
  for (uint64_t i = 0; i < a.n; i++) {
    uint64_t v = (uint64_t)a.d[i] << s;
    r.d[i + w] |= (uint32_t)v;
    r.d[i + w + 1] |= (uint32_t)(v >> 32);
  }
  bg_trim(&r);
  return r;
}
static Bg mag_shr1(Bg a) {
  Bg r = bg_alloc(a.n, 0);
  for (uint64_t i = 0; i < a.n; i++)
    r.d[i] = (a.d[i] >> 1) | (i + 1 < a.n ? (a.d[i + 1] & 1u) << 31 : 0u);
  bg_trim(&r);
  return r;
}
/* magnitude division by shift and subtract: a = q*b + r with r < b (b nonzero) */
static void mag_divmod(Bg a, Bg b, Bg *q, Bg *r) {
  uint64_t L = b.n + 1, bits = a.n * 32;
  uint32_t *rem = (uint32_t *)calloc(L, sizeof(uint32_t));
  uint32_t *bl = (uint32_t *)calloc(L, sizeof(uint32_t));
  Bg qq = bg_alloc(a.n, 0);
  Bg rr;
  if (rem == NULL || bl == NULL) die("out of memory");
  memcpy(bl, b.d, b.n * sizeof(uint32_t));
  for (uint64_t i = bits; i > 0; i--) {
    uint64_t bit = i - 1;
    uint32_t carry = (a.d[bit / 32] >> (bit % 32)) & 1u;
    int ge = 1;
    uint64_t j;
    for (j = 0; j < L; j++) {
      uint32_t nc = rem[j] >> 31;
      rem[j] = (rem[j] << 1) | carry;
      carry = nc;
    }
    for (j = L; j > 0; j--) {
      if (rem[j - 1] != bl[j - 1]) { ge = rem[j - 1] > bl[j - 1]; break; }
    }
    if (ge) {
      uint64_t br = 0;
      for (j = 0; j < L; j++) {
        uint64_t x = rem[j], y = (uint64_t)bl[j] + br;
        if (x >= y) { rem[j] = (uint32_t)(x - y); br = 0; }
        else { rem[j] = (uint32_t)(x + ((uint64_t)1 << 32) - y); br = 1; }
      }
      qq.d[bit / 32] |= (uint32_t)1u << (bit % 32);
    }
  }
  bg_trim(&qq);
  rr = bg_alloc(L, 0);
  memcpy(rr.d, rem, L * sizeof(uint32_t));
  bg_trim(&rr);
  *q = qq;
  *r = rr;
  free(rem);
  free(bl);
}

static Bg bg_add(Bg a, Bg b) {
  Bg r;
  if (a.neg == b.neg) {
    r = mag_add(a, b);
    r.neg = a.neg;
  } else {
    int c = mag_cmp(a.d, a.n, b.d, b.n);
    if (c == 0) return bg_zero();
    if (c > 0) { r = mag_sub(a, b); r.neg = a.neg; }
    else { r = mag_sub(b, a); r.neg = b.neg; }
  }
  bg_trim(&r);
  return r;
}
static Bg bg_neg(Bg a) { a.neg = !a.neg; bg_trim(&a); return a; }
static Bg bg_sub(Bg a, Bg b) { return bg_add(a, bg_neg(b)); }
static Bg bg_mul(Bg a, Bg b) {
  Bg r = mag_mul(a, b);
  r.neg = a.neg != b.neg;
  bg_trim(&r);
  return r;
}
static int bg_cmp(Bg a, Bg b) {
  int c;
  if (a.neg != b.neg) return a.neg ? -1 : 1;
  c = mag_cmp(a.d, a.n, b.d, b.n);
  return a.neg ? -c : c;
}
/* Lean's `/` and `%` on Int (Int.ediv, Int.emod): 0 <= r < |b|, a = b*q + r; b nonzero */
static void bg_divmod(Bg a, Bg b, Bg *q, Bg *r) {
  int bneg = b.neg;
  Bg qm, rm;
  mag_divmod(a, b, &qm, &rm);
  if (!a.neg) {
    qm.neg = bneg;
    bg_trim(&qm);
    *q = qm;
    *r = rm;
  } else if (rm.n == 0) {
    qm.neg = !bneg;
    bg_trim(&qm);
    *q = qm;
    *r = rm;
  } else {
    Bg babs = b;
    babs.neg = 0;
    qm = mag_add(qm, bg_u64(1, 0));
    qm.neg = !bneg;
    bg_trim(&qm);
    *q = qm;
    *r = mag_sub(babs, rm);
    bg_trim(r);
  }
}

/* the decimal text of an int (malloc'd, NUL-terminated; *len its length) */
static char *bg_dec_of(V v, uint64_t *len) {
  Bg a = bg_of(v);
  uint32_t *t = (uint32_t *)malloc((a.n ? a.n : 1) * sizeof(uint32_t));
  uint32_t *chunks = (uint32_t *)malloc((2 * a.n + 2) * sizeof(uint32_t));
  uint64_t n = a.n, nc = 0, i;
  char *s;
  if (t == NULL || chunks == NULL) die("out of memory");
  if (n) memcpy(t, a.d, n * sizeof(uint32_t));
  while (n > 0) {
    uint64_t rem = 0, j;
    for (j = n; j > 0; j--) {
      uint64_t cur = (rem << 32) | t[j - 1];
      t[j - 1] = (uint32_t)(cur / 1000000000u);
      rem = cur % 1000000000u;
    }
    chunks[nc++] = (uint32_t)rem;
    while (n > 0 && t[n - 1] == 0) n--;
  }
  s = (char *)malloc(nc * 10 + 4);
  if (s == NULL) die("out of memory");
  *len = 0;
  if (a.neg) s[(*len)++] = '-';
  if (nc == 0) {
    s[(*len)++] = '0';
  } else {
    *len += (uint64_t)sprintf(s + *len, "%u", chunks[nc - 1]);
    for (i = nc - 1; i > 0; i--) *len += (uint64_t)sprintf(s + *len, "%09u", chunks[i - 1]);
  }
  s[*len] = 0;
  free(t);
  free(chunks);
  return s;
}
/* an integer-valued finite double, exactly */
static Bg bg_from_dint(double t) {
  int neg = t < 0, e = 0;
  double a = neg ? -t : t, f;
  uint64_t mant;
  Bg r;
  if (a < 18446744073709551616.0) return bg_u64((uint64_t)a, neg);
  f = frexp(a, &e);                /* a = f * 2^e with f in [0.5, 1), e > 64 here */
  mant = (uint64_t)ldexp(f, 53);   /* a = mant * 2^(e - 53) */
  r = mag_shl(bg_u64(mant, 0), (uint64_t)(e - 53));
  r.neg = neg;
  bg_trim(&r);
  return r;
}

/* ---- primitives: helpers ---- */

NRT_INL int64_t getsmall(V v) {
  if (IS_IMM(v)) return SV(v);
  if (O(v)->kind != K_LIT || O(v)->n1 != LK_INT) outcome_stuck("primitive applied to a non-literal");
  return (int64_t)O(v)->n2;
}
/* an index, length or offset: a value beyond 64 bits clamps to the nearest 64-bit bound, which every
   array and string bound refuses (or which the allocation refuses) as the kernel does */
NRT_INL int64_t getidx(V v) {
  if (IS_IMM(v)) return SV(v);
  if (O(v)->kind == K_LIT && O(v)->n1 == LK_BIG) return O(v)->n2 ? INT64_MIN : INT64_MAX;
  return getsmall(v);
}
static uint64_t getbits(V v) {
  if (O(v)->kind != K_LIT) outcome_stuck("primitive applied to a non-literal");
  return O(v)->n2;
}
static int getbool(V v) {
  if (O(v)->kind != K_LIT || O(v)->n1 != LK_BOOL) outcome_stuck("primitive applied to a non-literal");
  return (int)O(v)->n2;
}
NRT_INL V mk_int64(int64_t x) { return nrt_mk_int(x); }
static V mk_bool(int b) { return nrt_mk_bool((uint8_t)(b ? 1 : 0)); }
static V mk_u(uint64_t kind, uint64_t bits) { return nrt_mk_bits(kind, bits); }

static const uint8_t *strbytes(V v, uint64_t *n) {
  if (O(v)->kind != K_STR) outcome_stuck("primitive applied to a non-string");
  *n = O(v)->n1;
  return O(v)->p;
}
static const uint8_t *bytesof(V v, uint64_t *n) {
  if (O(v)->kind != K_BYTES) outcome_stuck("primitive applied to a non-buffer");
  *n = O(v)->n1;
  bytes_reroot(BC(v));
  return BC(v)->data;
}
static V mk_str_copy(const uint8_t *b, uint64_t n) {
  uint8_t *c = (uint8_t *)gc_alloc(n + 1);
  if (c == NULL) die("out of memory");
  if (n) memcpy(c, b, n);
  c[n] = 0;
  return nrt_mk_str(c, n);
}


/* Lean's `/` and `%` on Int: Euclidean (the remainder is never negative) */
static int64_t e_mod(int64_t a, int64_t b) {
  int64_t r = a % b;
  if (r < 0) r += (b < 0 ? -b : b);
  return r;
}
static int64_t e_div(int64_t a, int64_t b) {
  int64_t r = e_mod(a, b);
  return (a - r) / b;
}

/* UTF-8: a code point count (non-continuation bytes) */
static uint64_t utf8_len(const uint8_t *s, uint64_t n) {
  uint64_t c = 0;
  for (uint64_t i = 0; i < n; i++) if ((s[i] & 0xC0) != 0x80) c++;
  return c;
}

static int utf8_valid(const uint8_t *s, uint64_t n) {
  uint64_t i = 0;
  while (i < n) {
    uint8_t c = s[i];
    uint64_t k;
    uint32_t cp;
    if (c < 0x80) { i++; continue; }
    else if (c >= 0xC2 && c <= 0xDF) { k = 1; cp = c & 0x1F; }
    else if (c >= 0xE0 && c <= 0xEF) { k = 2; cp = c & 0x0F; }
    else if (c >= 0xF0 && c <= 0xF4) { k = 3; cp = c & 0x07; }
    else return 0;
    if (i + k >= n) return 0;
    for (uint64_t j = 1; j <= k; j++) {
      uint8_t d = s[i + j];
      if ((d & 0xC0) != 0x80) return 0;
      cp = (cp << 6) | (d & 0x3F);
    }
    if ((k == 2 && cp < 0x800) || (k == 3 && (cp < 0x10000 || cp > 0x10FFFF))) return 0;
    if (cp >= 0xD800 && cp <= 0xDFFF) return 0;
    i += k + 1;
  }
  return 1;
}

/* ---- literals and environment: entry points of the generated program ---- */

/* ---- primitives: integers, booleans, strings ---- */

#define IS_SMALL(v) (IS_IMM(v) || (O(v)->kind == K_LIT && O(v)->n1 == LK_INT))

/* integers beyond 63 bits: values of up to 127 bits are computed in 128-bit arithmetic, the rest by the
 * unbounded-integer routines */
static int get_i128(V v, I128 *out) {
  Obj *o;
  if (IS_IMM(v)) { *out = (I128)SV(v); return 1; }
  o = O(v);
  if (o->kind != K_LIT) return 0;
  if (o->n1 == LK_INT) { *out = (I128)(int64_t)o->n2; return 1; }
  if (o->n1 == LK_BIG) {
    Limbs *L = (Limbs *)o->p;
    if (L->n <= 3) {
      U128 m = 0;
      for (uint64_t i = 0; i < L->n; i++) m |= (U128)L->d[i] << (32 * i);
      *out = o->n2 ? -(I128)m : (I128)m;
      return 1;
    }
  }
  return 0;
}
static V mk_i128(I128 x) {
  Limbs *L;
  V r;
  U128 m;
  uint64_t n = 0;
  int neg = x < 0;
  if (x >= (I128)INT64_MIN && x <= (I128)INT64_MAX) return nrt_mk_int((int64_t)x);
  m = neg ? (U128)0 - (U128)x : (U128)x;
  for (U128 t = m; t != 0; t >>= 32) n++;
  L = (Limbs *)gc_alloc(sizeof(Limbs) + n * sizeof(uint32_t));
  if (L == NULL) die("out of memory");
  L->n = n;
  for (uint64_t i = 0; i < n; i++) L->d[i] = (uint32_t)(m >> (32 * i));
  r = obj(K_LIT);
  O(r)->n1 = LK_BIG;
  O(r)->n2 = neg ? 1 : 0;
  O(r)->p = (uint8_t *)L;
  return r;
}
static V int_add_slow(V a, V b) {
  I128 x, y, r;
  if (get_i128(a, &x) && get_i128(b, &y) && !__builtin_add_overflow(x, y, &r)) return mk_i128(r);
  return bg_v(bg_add(bg_of(a), bg_of(b)));
}
static V int_sub_slow(V a, V b) {
  I128 x, y, r;
  if (get_i128(a, &x) && get_i128(b, &y) && !__builtin_sub_overflow(x, y, &r)) return mk_i128(r);
  return bg_v(bg_sub(bg_of(a), bg_of(b)));
}
static V int_mul_slow(V a, V b) {
  I128 x, y, r;
  if (get_i128(a, &x) && get_i128(b, &y) && !__builtin_mul_overflow(x, y, &r)) return mk_i128(r);
  return bg_v(bg_mul(bg_of(a), bg_of(b)));
}
static int int_cmp_slow(V a, V b) {
  I128 x, y;
  if (get_i128(a, &x) && get_i128(b, &y)) return x < y ? -1 : x > y;
  return bg_cmp(bg_of(a), bg_of(b));
}
NRT_INL V nrt_p_intAdd(V a, V b) {
  if (IS_IMM(a) && IS_IMM(b)) return mk_int64(SV(a) + SV(b));
  return int_add_slow(a, b);
}
NRT_INL V nrt_p_intSub(V a, V b) {
  if (IS_IMM(a) && IS_IMM(b)) return mk_int64(SV(a) - SV(b));
  return int_sub_slow(a, b);
}
NRT_INL V nrt_p_intMul(V a, V b) {
  int64_t r;
  if (IS_IMM(a) && IS_IMM(b) && !__builtin_mul_overflow(SV(a), SV(b), &r)) return mk_int64(r);
  return int_mul_slow(a, b);
}
static V int_div_slow(V a, V b) {
  Bg y, q, r;
  if (IS_SMALL(a) && IS_SMALL(b)) {
    int64_t x = SV(a), d = SV(b);
    if (d == 0) failp("division by zero");
    if (!(x == INT64_MIN && d == -1)) return mk_int64(e_div(x, d));
  }
  y = bg_of(b);
  if (y.n == 0) failp("division by zero");
  bg_divmod(bg_of(a), y, &q, &r);
  return bg_v(q);
}
static V int_mod_slow(V a, V b) {
  Bg y, q, r;
  if (IS_SMALL(a) && IS_SMALL(b)) {
    int64_t x = SV(a), d = SV(b);
    if (d == 0) failp("division by zero");
    if (d == -1) return mk_int64(0);
    return mk_int64(e_mod(x, d));
  }
  y = bg_of(b);
  if (y.n == 0) failp("division by zero");
  bg_divmod(bg_of(a), y, &q, &r);
  return bg_v(r);
}
NRT_INL V nrt_p_intDiv(V a, V b) {
  if (IS_IMM(a) && IS_IMM(b) && SV(b) > 0) return mk_int64(e_div(SV(a), SV(b)));
  return int_div_slow(a, b);
}
NRT_INL V nrt_p_intMod(V a, V b) {
  if (IS_IMM(a) && IS_IMM(b) && SV(b) > 0) return mk_int64(e_mod(SV(a), SV(b)));
  return int_mod_slow(a, b);
}
NRT_INL V nrt_p_intNeg(V a) {
  if (IS_SMALL(a) && SV(a) != INT64_MIN) return mk_int64(-SV(a));
  return bg_v(bg_neg(bg_of(a)));
}
NRT_INL V nrt_p_intLt(V a, V b) {
  if (IS_IMM(a) && IS_IMM(b)) return mk_bool(SV(a) < SV(b));
  return mk_bool(int_cmp_slow(a, b) < 0);
}
NRT_INL V nrt_p_intLe(V a, V b) {
  if (IS_IMM(a) && IS_IMM(b)) return mk_bool(SV(a) <= SV(b));
  return mk_bool(int_cmp_slow(a, b) <= 0);
}
NRT_INL V nrt_p_intEq(V a, V b) {
  if (IS_IMM(a) && IS_IMM(b)) return mk_bool(SV(a) == SV(b));
  return mk_bool(int_cmp_slow(a, b) == 0);
}

NRT_INL V nrt_p_boolNot(V a) { return mk_bool(!getbool(a)); }
NRT_INL V nrt_p_boolAnd(V a, V b) { return mk_bool(getbool(a) && getbool(b)); }
NRT_INL V nrt_p_boolOr(V a, V b) { return mk_bool(getbool(a) || getbool(b)); }
NRT_INL V nrt_p_boolEq(V a, V b) { return mk_bool((getbool(a) != 0) == (getbool(b) != 0)); }

/* A string value: n1 is its length, p its bytes, n2 the capacity of the bytes block, q the fill
 * count of the block (as for arrays): appending to the newest version of a block writes in place, any
 * other append copies into a block of twice the length. */
V nrt_p_strAppend(V a, V b) {
  uint64_t na, nb, cap;
  const uint8_t *sa = strbytes(a, &na), *sb = strbytes(b, &nb);
  uint64_t *fill = (uint64_t *)O(a)->q;
  uint8_t *c;
  V r;
  if (fill != NULL && *fill == na && na + nb <= O(a)->n2) {
    if (nb) memmove(O(a)->p + na, sb, nb);
    *fill = na + nb;
    r = obj(K_STR);
    O(r)->n1 = na + nb;
    O(r)->n2 = O(a)->n2;
    O(r)->p = O(a)->p;
    O(r)->q = (uint8_t *)fill;
    return r;
  }
  cap = 2 * (na + nb) + 16;
  c = (uint8_t *)gc_alloc(cap);
  if (na) memcpy(c, sa, na);
  if (nb) memcpy(c + na, sb, nb);
  r = obj(K_STR);
  O(r)->n1 = na + nb;
  O(r)->n2 = cap;
  O(r)->p = c;
  O(r)->q = (uint8_t *)gc_alloc(sizeof(uint64_t));
  *(uint64_t *)O(r)->q = na + nb;
  return r;
}
V nrt_p_strEq(V a, V b) {
  uint64_t na, nb;
  const uint8_t *sa = strbytes(a, &na), *sb = strbytes(b, &nb);
  return mk_bool(na == nb && (na == 0 || memcmp(sa, sb, na) == 0));
}
V nrt_p_strLt(V a, V b) {
  uint64_t na, nb;
  const uint8_t *sa = strbytes(a, &na), *sb = strbytes(b, &nb);
  uint64_t m = na < nb ? na : nb;
  int c = m ? memcmp(sa, sb, m) : 0;
  return mk_bool(c < 0 || (c == 0 && na < nb));
}
V nrt_p_strLen(V a) { uint64_t n; const uint8_t *s = strbytes(a, &n); return mk_int64((int64_t)utf8_len(s, n)); }
V nrt_p_strByteLen(V a) { uint64_t n; strbytes(a, &n); return mk_int64((int64_t)n); }
V nrt_p_strOfInt(V a) {
  uint64_t n;
  char *d = bg_dec_of(a, &n);
  V r = mk_str_copy((const uint8_t *)d, n);
  free(d);
  return r;
}
V nrt_p_strByteAt(V s, V i) {
  uint64_t n;
  const uint8_t *b = strbytes(s, &n);
  int64_t k = getidx(i);
  if (!(k >= 0 && (uint64_t)k < n)) failp("str.byteAt: index out of range");
  return mk_u(LK_U8, b[k]);
}
V nrt_p_strOfBytes(V bs) {
  uint64_t n;
  const uint8_t *b = bytesof(bs, &n);
  if (!utf8_valid(b, n)) failp("str.ofBytes: not valid UTF-8");
  return mk_str_copy(b, n);
}
V nrt_p_strSlice(V s, V off, V len) {
  uint64_t n;
  const uint8_t *b = strbytes(s, &n);
  int64_t o = getidx(off), l = getidx(len);
  if (!(o >= 0 && l >= 0 && (uint64_t)o + (uint64_t)l <= n)) failp("str.slice: range out of bounds");
  if ((o < (int64_t)n && (b[o] & 0xC0) == 0x80) || ((uint64_t)o + (uint64_t)l < n && (b[o + l] & 0xC0) == 0x80))
    failp("str.slice: not on character boundaries");
  if (!utf8_valid(b + o, (uint64_t)l)) failp("str.slice: not on character boundaries");
  return mk_str_copy(b + o, (uint64_t)l);
}

/* ---- primitives: 64-bit unsigned (Noema u64*) ---- */

V nrt_p_u64Add(V a, V b) { return mk_u(LK_U64, getbits(a) + getbits(b)); }
V nrt_p_u64Sub(V a, V b) { return mk_u(LK_U64, getbits(a) - getbits(b)); }
V nrt_p_u64Mul(V a, V b) { return mk_u(LK_U64, getbits(a) * getbits(b)); }
V nrt_p_u64AddChecked(V a, V b) {
  uint64_t r;
  if (__builtin_add_overflow(getbits(a), getbits(b), &r)) failp("u64 overflow");
  return mk_u(LK_U64, r);
}
V nrt_p_u64SubChecked(V a, V b) {
  if (getbits(b) > getbits(a)) failp("u64 underflow");
  return mk_u(LK_U64, getbits(a) - getbits(b));
}
V nrt_p_u64MulChecked(V a, V b) {
  uint64_t r;
  if (__builtin_mul_overflow(getbits(a), getbits(b), &r)) failp("u64 overflow");
  return mk_u(LK_U64, r);
}
V nrt_p_u64Lt(V a, V b) { return mk_bool(getbits(a) < getbits(b)); }
V nrt_p_u64Eq(V a, V b) { return mk_bool(getbits(a) == getbits(b)); }
V nrt_p_u64OfInt(V a) {
  Bg x = bg_of(a);
  if (x.neg || x.n > 2) failp("u64 out of range");
  return mk_u(LK_U64, bg_mag64(x));
}
V nrt_p_u64ToInt(V a) { return bg_v(bg_u64(getbits(a), 0)); }

/* ---- primitives: fixed-width integers (codes in the header comment) ---- */

/* Width codes are those of the canonical encoding (`Noema.Canon.IntWidth.toN`): 0 u8, 1 u16, 2 u32,
 * 3 u64, 4 i32, 5 i64, and (WG-6416) 6 i8, 7 i16, 8 u128, 9 i128.  Widths up to 64 bits are computed
 * on a 64-bit pattern through `__int128`; the 128-bit widths on `unsigned __int128` patterns with the
 * compiler's overflow builtins (their exact integer value does not fit `__int128`). */
#define NW 10
static const int width_bits[NW] = { 8, 16, 32, 64, 32, 64, 8, 16, 128, 128 };
static const int width_signed[NW] = { 0, 0, 0, 0, 1, 1, 1, 1, 0, 1 };
static const char *width_name[NW] = { "u8", "u16", "u32", "u64", "i32", "i64", "i8", "i16", "u128", "i128" };

static __int128 w_mod(int w) { return ((__int128)1) << width_bits[w]; }

static __int128 w_toint(int w, uint64_t a) {
  __int128 x = (__int128)a;
  if (width_signed[w] && x >= (w_mod(w) >> 1)) x -= w_mod(w);
  return x;
}

static uint64_t w_wrap(int w, __int128 x) {
  __int128 m = w_mod(w);
  __int128 r = x % m;
  if (r < 0) r += m;
  return (uint64_t)r;
}

static __int128 w_min(int w) { return width_signed[w] ? -(((__int128)1) << (width_bits[w] - 1)) : 0; }
static __int128 w_max(int w) { return width_signed[w] ? (((__int128)1) << (width_bits[w] - 1)) - 1 : w_mod(w) - 1; }

static V w_lit(int w, uint64_t bits) {
  static const uint64_t kinds[NW] = { LK_U8, LK_U16, LK_U32, LK_U64, LK_I32, LK_I64, LK_I8, LK_I16, 0, 0 };
  return mk_u(kinds[w], bits);
}

static int width_of_lit(V v) {
  /* the width of a fixed-width literal, from its kind */
  switch (O(v)->n1) {
    case LK_U8: return 0;
    case LK_U16: return 1;
    case LK_U32: return 2;
    case LK_U64: return 3;
    case LK_I32: return 4;
    case LK_I64: return 5;
    case LK_I8: return 6;
    case LK_I16: return 7;
    case LK_U128: return 8;
    case LK_I128: return 9;
    default: outcome_stuck("fixed-width primitive applied to a non-integer");
  }
  return 0;
}

static uint64_t w_arg(int w, V v) {
  if (O(v)->kind != K_LIT) outcome_stuck("primitive applied to a non-literal");
  if (width_of_lit(v) != w) outcome_stuck("fixed-width primitive: width mismatch");
  return O(v)->n2;
}

/* ---- the 128-bit widths ---- */

static int w_wide(int w) { return width_bits[w] == 128; }

static U128 w128_arg(int w, V v) {
  if (O(v)->kind != K_LIT) outcome_stuck("primitive applied to a non-literal");
  if (width_of_lit(v) != w) outcome_stuck("fixed-width primitive: width mismatch");
  return lit128(v);
}

static V w128_lit(int w, U128 x) {
  return nrt_mk_wide(w == 8 ? LK_U128 : LK_I128, (uint64_t)x, (uint64_t)(x >> 64));
}

static V w128_binop(int w, uint64_t op, U128 a, U128 b) {
  int sg = width_signed[w];
  I128 sa = (I128)a, sb = (I128)b;
  I128 smin = (I128)((U128)1 << 127);
  char msg[64];
  switch (op) {
    case 0: return w128_lit(w, a + b);
    case 1: return w128_lit(w, a - b);
    case 2: return w128_lit(w, a * b);
    case 3: case 4: case 5: {
      int ovf;
      U128 ur = 0;
      I128 sr = 0;
      if (sg) {
        ovf = op == 3 ? __builtin_add_overflow(sa, sb, &sr) : op == 4 ? __builtin_sub_overflow(sa, sb, &sr)
                                                                       : __builtin_mul_overflow(sa, sb, &sr);
        ur = (U128)sr;
      } else {
        ovf = op == 3 ? __builtin_add_overflow(a, b, &ur) : op == 4 ? __builtin_sub_overflow(a, b, &ur)
                                                                     : __builtin_mul_overflow(a, b, &ur);
      }
      if (ovf) { snprintf(msg, sizeof msg, "%s overflow", width_name[w]); failp(msg); }
      return w128_lit(w, ur);
    }
    case 6: case 7:
      if (b == 0) failp("division by zero");
      if (sg && sa == smin && sb == -1) failp("signed division overflow");
      if (sg) return w128_lit(w, (U128)(op == 6 ? sa / sb : sa % sb));
      return w128_lit(w, op == 6 ? a / b : a % b);
    case 8: return w128_lit(w, a & b);
    case 9: return w128_lit(w, a | b);
    case 10: return w128_lit(w, a ^ b);
    case 11: case 12: {
      /* the amount is read in the shifted value's own type: never masked, a negative one is refused */
      int ok = sg ? (sb >= 0 && sb < 128) : (b < 128);
      if (!ok) failp("shift amount out of range");
      if (op == 11) return w128_lit(w, a << (int)b);
      return w128_lit(w, sg ? (U128)(sa >> (int)b) : a >> (int)b);
    }
    default: outcome_stuck("unknown integer operator");
  }
  return NULL;
}

static V w_binop(int w, uint64_t op, uint64_t a, uint64_t b) {
  __int128 x = w_toint(w, a), y = w_toint(w, b);
  __int128 r = 0;
  char msg[64];
  switch (op) {
    case 0: return w_lit(w, w_wrap(w, x + y));
    case 1: return w_lit(w, w_wrap(w, x - y));
    case 2: return w_lit(w, w_wrap(w, x * y));
    case 3: case 4: case 5:
      r = op == 3 ? x + y : op == 4 ? x - y : x * y;
      if (r < w_min(w) || r > w_max(w)) { snprintf(msg, sizeof msg, "%s overflow", width_name[w]); failp(msg); }
      return w_lit(w, w_wrap(w, r));
    case 6: case 7:
      if (y == 0) failp("division by zero");
      if (width_signed[w] && x == w_min(w) && y == -1) failp("signed division overflow");
      r = op == 6 ? x / y : x % y; /* truncating: Int.tdiv / Int.tmod */
      return w_lit(w, w_wrap(w, r));
    case 8: return w_lit(w, a & b);
    case 9: return w_lit(w, a | b);
    case 10: return w_lit(w, a ^ b);
    case 11:
      if (!(y >= 0 && y < width_bits[w])) failp("shift amount out of range");
      return w_lit(w, w_wrap(w, (__int128)a << (int)y));
    case 12:
      if (!(y >= 0 && y < width_bits[w])) failp("shift amount out of range");
      return w_lit(w, w_wrap(w, x >> (int)y));
    default: outcome_stuck("unknown integer operator");
  }
  return NULL;
}

V nrt_p_iBin(uint64_t op, uint64_t wcode, V a, V b) {
  int w = (int)wcode;
  if (w_wide(w)) return w128_binop(w, op, w128_arg(w, a), w128_arg(w, b));
  return w_binop(w, op, w_arg(w, a), w_arg(w, b));
}
V nrt_p_iUn(uint64_t op, uint64_t wcode, V a) {
  int w = (int)wcode;
  if (w_wide(w)) {
    U128 x = w128_arg(w, a);
    return w128_lit(w, op == 0 ? ~x : (U128)0 - x);
  }
  uint64_t x = w_arg(w, a);
  if (op == 0) return w_lit(w, w_wrap(w, -w_toint(w, x) - 1));
  return w_lit(w, w_wrap(w, -w_toint(w, x)));
}
V nrt_p_iCmp(uint64_t c, uint64_t wcode, V a, V b) {
  int w = (int)wcode;
  int r = 0;
  if (w_wide(w)) {
    U128 ua = w128_arg(w, a), ub = w128_arg(w, b);
    int lt = width_signed[w] ? (I128)ua < (I128)ub : ua < ub;
    int eq = ua == ub;
    switch (c) {
      case 0: r = eq; break;
      case 1: r = !eq; break;
      case 2: r = lt; break;
      case 3: r = lt || eq; break;
      case 4: r = !lt && !eq; break;
      case 5: r = !lt; break;
      default: outcome_stuck("unknown comparison");
    }
    return mk_bool(r);
  }
  __int128 x = w_toint(w, w_arg(w, a)), y = w_toint(w, w_arg(w, b));
  switch (c) {
    case 0: r = x == y; break;
    case 1: r = x != y; break;
    case 2: r = x < y; break;
    case 3: r = x <= y; break;
    case 4: r = y < x; break;
    case 5: r = y <= x; break;
    default: outcome_stuck("unknown comparison");
  }
  return mk_bool(r);
}
V nrt_p_iConv(uint64_t src, uint64_t dst, V a) {
  int s = (int)src, d = (int)dst;
  /* the source's integer value as a 128-bit pattern (sign- or zero-extended), then reduced to `d` */
  U128 pat = w_wide(s) ? w128_arg(s, a) : (U128)w_toint(s, w_arg(s, a));
  if (w_wide(d)) return w128_lit(d, pat);
  return w_lit(d, w_wrap(d, (I128)(U128)(pat & (U128)(w_mod(d) - 1))));
}

/* a non-negative magnitude (below 2^128) as an int value */
static Bg bg_from_mag128(U128 m, int neg) {
  Bg r = bg_alloc(4, neg);
  for (int i = 0; i < 4; i++) { r.d[i] = (uint32_t)m; m >>= 32; }
  bg_trim(&r);
  return r;
}
/* the magnitude of an int of at most 128 bits */
static U128 bg_mag128(Bg a) {
  U128 m = 0;
  for (uint64_t i = a.n; i > 0 && i <= 4; i--) m = (m << 32) | a.d[i - 1];
  return m;
}

V nrt_p_iOfInt(uint64_t wcode, V a) {
  int w = (int)wcode;
  Bg x = bg_of(a);
  char msg[64];
  if (w_wide(w)) {
    Bg lo, hi;
    if (width_signed[w]) { lo = bg_from_mag128((U128)1 << 127, 1); hi = bg_from_mag128(((U128)1 << 127) - 1, 0); }
    else { lo = bg_zero(); hi = bg_from_mag128(~(U128)0, 0); }
    if (bg_cmp(x, lo) < 0 || bg_cmp(x, hi) > 0) {
      snprintf(msg, sizeof msg, "%s out of range", width_name[w]);
      failp(msg);
    }
    { U128 m = bg_mag128(x); return w128_lit(w, x.neg ? (U128)0 - m : m); }
  }
  if (bg_cmp(x, bg_i128(w_min(w))) < 0 || bg_cmp(x, bg_i128(w_max(w))) > 0) {
    snprintf(msg, sizeof msg, "%s out of range", width_name[w]);
    failp(msg);
  }
  return w_lit(w, w_wrap(w, bg_to128(x)));
}
V nrt_p_iToInt(uint64_t wcode, V a) {
  int w = (int)wcode;
  if (w_wide(w)) {
    U128 x = w128_arg(w, a);
    if (width_signed[w] && (I128)x < 0) return bg_v(bg_from_mag128((U128)0 - x, 1));
    return bg_v(bg_from_mag128(x, 0));
  }
  __int128 x = w_toint(w, w_arg(w, a));
  return bg_v(bg_i128(x));
}

/* ---- primitives: Unicode scalar values (WG-6416) ---- */

V nrt_p_charOfU32(V a) {
  uint64_t n;
  if (O(a)->kind != K_LIT || O(a)->n1 != LK_U32) outcome_stuck("primitive applied to a non-literal");
  n = O(a)->n2;
  if (!(n < 0xD800 || (n > 0xDFFF && n < 0x110000))) failp("char: not a Unicode scalar value");
  return mk_u(LK_CHAR, n);
}
V nrt_p_charToU32(V a) {
  if (O(a)->kind != K_LIT || O(a)->n1 != LK_CHAR) outcome_stuck("primitive applied to a non-literal");
  return mk_u(LK_U32, O(a)->n2);
}
V nrt_p_charCmp(uint64_t c, V a, V b) {
  uint64_t x, y;
  int r = 0;
  if (O(a)->kind != K_LIT || O(a)->n1 != LK_CHAR || O(b)->kind != K_LIT || O(b)->n1 != LK_CHAR)
    outcome_stuck("primitive applied to a non-literal");
  x = O(a)->n2; y = O(b)->n2;
  switch (c) {
    case 0: r = x == y; break;
    case 1: r = x != y; break;
    case 2: r = x < y; break;
    case 3: r = x <= y; break;
    case 4: r = x > y; break;
    case 5: r = x >= y; break;
    default: outcome_stuck("unknown comparison");
  }
  return mk_bool(r);
}

/* ---- primitives: floating point (IEEE-754 binary32 / binary64 as Noema.Core.Num) ----
 * Bit patterns are carried in the low bits of a uint64 (binary32 in the low 32).  The NaN policy is
 * the kernel's: an operation with a NaN operand returns the first NaN operand, quieted; an invalid
 * operation without one returns the default NaN; min and max are `a < b ? a : b` and
 * `a > b ? a : b`; neg, abs and the bit casts only touch the sign bit. */

#define F32_DEFAULT_NAN 0xFFC00000u
#define F64_DEFAULT_NAN 0xFFF8000000000000ull

static int fnan(int w, uint64_t b) {
  if (w == 0) return (((uint32_t)b) & 0x7F800000u) == 0x7F800000u && (((uint32_t)b) & 0x007FFFFFu) != 0;
  return (b & 0x7FF0000000000000ull) == 0x7FF0000000000000ull && (b & 0x000FFFFFFFFFFFFFull) != 0;
}
static uint64_t fquiet(int w, uint64_t b) { return w == 0 ? (uint64_t)(((uint32_t)b) | 0x00400000u) : (b | 0x0008000000000000ull); }
static float f32of(uint64_t b) { uint32_t u = (uint32_t)b; float f; memcpy(&f, &u, 4); return f; }
static double f64of(uint64_t b) { double d; memcpy(&d, &b, 8); return d; }
static uint64_t f32bits(float f) { uint32_t u; memcpy(&u, &f, 4); return u; }
static uint64_t f64bits(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }

/* the bit pattern of a float literal, checked against its width */
static uint64_t fbits_arg(int w, V v) {
  if (O(v)->kind != K_LIT) outcome_stuck("primitive applied to a non-literal");
  if (O(v)->n1 != (w == 0 ? LK_F32 : LK_F64)) outcome_stuck("float primitive: width mismatch");
  return O(v)->n2;
}
static V mk_float(int w, uint64_t bits) { return mk_u(w == 0 ? LK_F32 : LK_F64, w == 0 ? (bits & 0xFFFFFFFFu) : bits); }

static uint64_t farith(int op, int w, uint64_t a, uint64_t b) {
  if (op >= 4) {
    if (w == 0) { float x = f32of(a), y = f32of(b); float r = op == 4 ? (x < y ? x : y) : (x > y ? x : y); return f32bits(r); }
    else { double x = f64of(a), y = f64of(b); double r = op == 4 ? (x < y ? x : y) : (x > y ? x : y); return f64bits(r); }
  }
  if (fnan(w, a)) return fquiet(w, a);
  if (fnan(w, b)) return fquiet(w, b);
  if (w == 0) {
    float x = f32of(a), y = f32of(b), r;
    switch (op) {
      case 0: r = x + y; break;
      case 1: r = x - y; break;
      case 2: r = x * y; break;
      default: r = x / y; break;
    }
    if (r != r) return F32_DEFAULT_NAN;
    return f32bits(r);
  } else {
    double x = f64of(a), y = f64of(b), r;
    switch (op) {
      case 0: r = x + y; break;
      case 1: r = x - y; break;
      case 2: r = x * y; break;
      default: r = x / y; break;
    }
    if (r != r) return F64_DEFAULT_NAN;
    return f64bits(r);
  }
}

V nrt_p_fBin(uint64_t op, uint64_t w, V a, V b) {
  int wi = (int)w;
  return mk_float(wi, farith((int)op, wi, fbits_arg(wi, a), fbits_arg(wi, b)));
}

V nrt_p_fUn(uint64_t op, uint64_t wcode, V a) {
  int w = (int)wcode;
  uint64_t x = fbits_arg(w, a);
  uint64_t sign = w == 0 ? 0x80000000u : 0x8000000000000000ull;
  uint64_t mag = w == 0 ? 0x7FFFFFFFu : 0x7FFFFFFFFFFFFFFFull;
  if (op == 0) return mk_float(w, (x ^ sign));
  if (op == 1) return mk_float(w, (x & mag));
  /* sqrt */
  if (fnan(w, x)) return mk_float(w, fquiet(w, x));
  if (w == 0) {
    float f = f32of(x);
    if (f < 0) return mk_float(w, F32_DEFAULT_NAN);
    return mk_float(w, f32bits(sqrtf(f)));
  } else {
    double d = f64of(x);
    if (d < 0) return mk_float(w, F64_DEFAULT_NAN);
    return mk_float(w, f64bits(sqrt(d)));
  }
}

V nrt_p_fFma(uint64_t wcode, V a, V b, V c) {
  int w = (int)wcode;
  uint64_t x = fbits_arg(w, a), y = fbits_arg(w, b), z = fbits_arg(w, c), r;
  if (fnan(w, x)) return mk_float(w, fquiet(w, x));
  if (fnan(w, y)) return mk_float(w, fquiet(w, y));
  if (fnan(w, z)) return mk_float(w, fquiet(w, z));
  if (w == 0) {
    float q = fmaf(f32of(x), f32of(y), f32of(z));
    r = q != q ? F32_DEFAULT_NAN : f32bits(q);
  } else {
    double q = fma(f64of(x), f64of(y), f64of(z));
    r = q != q ? F64_DEFAULT_NAN : f64bits(q);
  }
  return mk_float(w, r);
}

V nrt_p_fCmp(uint64_t c, uint64_t wcode, V a, V b) {
  int w = (int)wcode;
  int r = 0;
  if (w == 0) {
    float x = f32of(fbits_arg(w, a)), y = f32of(fbits_arg(w, b));
    switch (c) { case 0: r = x == y; break; case 1: r = x != y; break; case 2: r = x < y; break;
      case 3: r = x <= y; break; case 4: r = x > y; break; case 5: r = x >= y; break;
      default: outcome_stuck("unknown comparison"); }
  } else {
    double x = f64of(fbits_arg(w, a)), y = f64of(fbits_arg(w, b));
    switch (c) { case 0: r = x == y; break; case 1: r = x != y; break; case 2: r = x < y; break;
      case 3: r = x <= y; break; case 4: r = x > y; break; case 5: r = x >= y; break;
      default: outcome_stuck("unknown comparison"); }
  }
  return mk_bool(r);
}

V nrt_p_fUno(uint64_t wcode, V a, V b) {
  int w = (int)wcode;
  return mk_bool(fnan(w, fbits_arg(w, a)) || fnan(w, fbits_arg(w, b)));
}

/* binary32 -> binary64: NaNs keep sign and payload (shifted up 29 bits), quieted (cvtss2sd) */
V nrt_p_fExt(V a) {
  uint64_t x = fbits_arg(0, a);
  if (fnan(0, x)) {
    uint64_t r = ((x & 0x80000000u) << 32) | 0x7FF0000000000000ull | ((x & 0x007FFFFFu) << 29) | 0x0008000000000000ull;
    return mk_float(1, r);
  }
  return mk_float(1, f64bits((double)f32of(x)));
}

/* binary64 -> binary32: NaNs keep sign and the 22 payload bits below the quiet bit, quieted (cvtsd2ss) */
V nrt_p_fTrunc(V a) {
  uint64_t x = fbits_arg(1, a);
  if (fnan(1, x)) {
    uint64_t r = ((x >> 32) & 0x80000000u) | 0x7F800000u | ((x >> 29) & 0x003FFFFFu) | 0x00400000u;
    return mk_float(0, r);
  }
  return mk_float(0, f32bits((float)f64of(x)));
}

/* integer to float: the kernel's `ofInt`, rounded once to nearest-even.  A value wider than 64 bits
   keeps its top 64 bits, with the bits below them folded into the lowest bit (a sticky bit), which
   rounds the same as the exact value because the format is narrower than 63 bits. */
V nrt_p_fOfInt(uint64_t wcode, V a) {
  int w = (int)wcode;
  Bg x = bg_of(a);
  uint64_t L = 0, shift = 0, m = 0, k;
  int sticky = 0;
  if (x.n > 0) L = (x.n - 1) * 32 + (uint64_t)(32 - __builtin_clz(x.d[x.n - 1]));
  if (L > 64) {
    shift = L - 64;
    for (k = 0; k < 64; k++) {
      uint64_t bt = shift + k;
      m |= (uint64_t)((x.d[bt / 32] >> (bt % 32)) & 1u) << k;
    }
    for (k = 0; k < shift / 32; k++) if (x.d[k]) sticky = 1;
    if (shift % 32 && (x.d[shift / 32] & ((1u << (shift % 32)) - 1u))) sticky = 1;
    if (sticky) m |= 1u;
  } else {
    m = bg_mag64(x);
  }
  if (w == 0) {
    float f = (float)m;
    if (L > 64) f = ldexpf(f, (int)shift);
    if (x.neg) f = -f;
    return mk_float(0, f32bits(f));
  }
  {
    double d = (double)m;
    if (L > 64) d = ldexp(d, (int)shift);
    if (x.neg) d = -d;
    return mk_float(1, f64bits(d));
  }
}

/* the truncation of a finite float toward zero, as the kernel's `toIntTrunc` (failures as there) */
static double ftrunc_checked(int w, uint64_t x) {
  double d = w == 0 ? (double)f32of(x) : f64of(x);
  if (d != d) failp("float to int: NaN");
  if (isinf(d)) failp("float to int: infinity");
  return trunc(d);
}

V nrt_p_fToInt(uint64_t wcode, V a) {
  int w = (int)wcode;
  double t = ftrunc_checked(w, fbits_arg(w, a));
  if (t >= -9223372036854775808.0 && t < 9223372036854775808.0) return mk_int64((int64_t)t);
  return bg_v(bg_from_dint(t));
}

/* truncation saturating at the destination's bounds; a NaN gives 0 (the kernel's `toIntSat`) */
V nrt_p_fToIntSat(uint64_t wcode, uint64_t dcode, V a) {
  int w = (int)wcode, d = (int)dcode;
  uint64_t x = fbits_arg(w, a);
  double t;
  double hi_excl, lo_val;
  if (fnan(w, x)) return w_wide(d) ? w128_lit(d, 0) : w_lit(d, 0);
  t = trunc(w == 0 ? (double)f32of(x) : f64of(x));
  if (w_wide(d)) {
    if (width_signed[d]) {
      if (t >= ldexp(1.0, 127)) return w128_lit(d, ((U128)1 << 127) - 1);
      if (t < -ldexp(1.0, 127)) return w128_lit(d, (U128)1 << 127);
      return w128_lit(d, (U128)(I128)t);
    }
    if (t >= ldexp(1.0, 128)) return w128_lit(d, ~(U128)0);
    if (t < 0.0) return w128_lit(d, 0);
    return w128_lit(d, (U128)t);
  }
  hi_excl = width_signed[d] ? ldexp(1.0, width_bits[d] - 1) : ldexp(1.0, width_bits[d]);
  lo_val = width_signed[d] ? -ldexp(1.0, width_bits[d] - 1) : 0.0;
  if (t >= hi_excl) return w_lit(d, w_wrap(d, w_max(d)));
  if (t < lo_val) return w_lit(d, w_wrap(d, w_min(d)));
  return w_lit(d, w_wrap(d, (__int128)t));
}

/* bit casts: the bits of the literal, of the other width kind */
V nrt_p_fToBits(uint64_t wcode, V a) {
  int w = (int)wcode;
  uint64_t x = fbits_arg(w, a);
  return mk_u(w == 0 ? LK_U32 : LK_U64, x);
}
V nrt_p_fOfBits(uint64_t wcode, V a) {
  int w = (int)wcode;
  uint64_t x = getbits(a);
  return mk_float(w, x);
}

/* ---- primitives: byte buffers (immutable; little endian; Noema.Core.Num) ---- */

static const char *bytes_oob = "bytes: out of bounds";

V nrt_p_bytesMake(V len, V fill) {
  int64_t n = getidx(len);
  uint64_t f = getbits(fill);
  if (n < 0) failp("bytes: negative length");
  uint8_t *c = (uint8_t *)gc_alloc((size_t)n + 1);
  if (c == NULL) die("out of memory");
  memset(c, (int)f, (size_t)n);
  return nrt_mk_bytes(c, (uint64_t)n);
}
V nrt_p_bytesLen(V b) { uint64_t n; bytesof(b, &n); return mk_int64((int64_t)n); }
/* kcode: an integer width (0..5), a float (6 binary32, 7 binary64), or an integer width added by
 * WG-6416 (its width code + 2: 8 i8, 9 i16, 10 u128, 11 i128), the numbering of `Canon.MemScalar.toN` */
V nrt_p_bytesGet(uint64_t kcode, V b, V off) {
  uint64_t n;
  const uint8_t *p = bytesof(b, &n);
  int64_t o = getidx(off);
  int w = (int)kcode;
  uint64_t k, r = 0;
  U128 r128 = 0;
  if (w >= 8) w -= 2;
  if (w == 6 || w == 7) {
    if (kcode < 8) k = w == 6 ? 4 : 8; else k = (uint64_t)width_bits[w] / 8;
  } else {
    k = (uint64_t)width_bits[w] / 8;
  }
  if (!(o >= 0 && (uint64_t)o + k <= n)) failp(bytes_oob);
  if (kcode < 8 && (w == 6 || w == 7)) {
    for (uint64_t i = k; i > 0; i--) r = (r << 8) | p[(uint64_t)o + i - 1];
    return mk_float(w == 6 ? 0 : 1, r);
  }
  if (w_wide(w)) {
    for (uint64_t i = k; i > 0; i--) r128 = (r128 << 8) | p[(uint64_t)o + i - 1];
    return w128_lit(w, r128);
  }
  for (uint64_t i = k; i > 0; i--) r = (r << 8) | p[(uint64_t)o + i - 1];
  return w_lit(w, r);
}
V nrt_p_bytesSet(uint64_t kcode, V b, V off, V v) {
  uint64_t n;
  int64_t o = getidx(off);
  int w = (int)kcode;
  uint64_t k, i;
  U128 x;
  uint8_t saved[16];
  BCell *cb;
  V nb;
  uint8_t *D;
  bytesof(b, &n);                     /* moves the root to b: b's cell is then the buffer's root */
  if (w >= 8) w -= 2;
  if (kcode < 8 && (w == 6 || w == 7)) {
    k = w == 6 ? 4 : 8;
    x = fbits_arg(w == 6 ? 0 : 1, v);
  } else if (w_wide(w)) {
    k = 16;
    x = w128_arg(w, v);
  } else {
    k = (uint64_t)width_bits[w] / 8;
    x = w_arg(w, v);
  }
  if (!(o >= 0 && (uint64_t)o + k <= n)) failp(bytes_oob);
  cb = BC(b);
  D = cb->data;
  memcpy(saved, D + o, (size_t)k);
  for (i = 0; i < k; i++) D[(uint64_t)o + i] = (uint8_t)(x >> (8 * i));
  nb = bytes_new(D, n);
  cb->diff = 1;
  cb->idx = (uint64_t)o;
  cb->k = k;
  memcpy(cb->saved, saved, (size_t)k);
  cb->next = BC(nb);
  cb->data = NULL;
  return nb;
}
V nrt_p_bytesSlice(V b, V off, V len) {
  uint64_t n;
  const uint8_t *p = bytesof(b, &n);
  int64_t o = getidx(off), l = getidx(len);
  uint8_t *c;
  if (!(o >= 0 && l >= 0 && (uint64_t)o + (uint64_t)l <= n)) failp(bytes_oob);
  c = (uint8_t *)gc_alloc((size_t)l + 1);
  if (c == NULL) die("out of memory");
  if (l) memcpy(c, p + o, (size_t)l);
  c[l] = 0;
  return nrt_mk_bytes(c, (uint64_t)l);
}
V nrt_p_bytesConcat(V a, V b) {
  uint64_t na, nb;
  const uint8_t *pa = bytesof(a, &na), *pb = bytesof(b, &nb);
  uint8_t *c = (uint8_t *)gc_alloc(na + nb + 1);
  if (c == NULL) die("out of memory");
  if (na) memcpy(c, pa, na);
  if (nb) memcpy(c + na, pb, nb);
  c[na + nb] = 0;
  return nrt_mk_bytes(c, na + nb);
}

/* ---- primitives: arrays (Noema.Core.Arr: failures as the kernel's arrOob / arrNegLen) ---- */

static const char *arr_oob = "array: out of bounds";
static const char *arr_neg = "array: negative length";

/* An array value (versions of one items block, by rerooting; the scheme of the byte buffers).  n1 is the
 * length.  The newest version of a block is its root: p its items, n2 their capacity, q NULL.  Every other
 * version is a difference from a neighbour: q is that version, and n2 says how it differs: an index (the
 * version is the neighbour with that item replaced by the old value in p), ARR_TRUNC (the neighbour cut to
 * this version's length) or ARR_EXT (the neighbour with the items saved in p appended).  A set or a push on the
 * root works in place and makes the old root a difference of the new one, so a version used once (as a loop
 * uses it) costs O(1) a step; reading or changing an older version first moves the root to it, replaying the
 * differences on the way.  An array that grows past its capacity gets a block of its own. */
#define ARR_TRUNC (~(uint64_t)0)
#define ARR_EXT (~(uint64_t)1)
static V arr_new(uint64_t cap) {
  V r = obj(K_ARR);
  O(r)->n2 = cap;
  O(r)->p = (uint8_t *)gc_alloc((cap ? cap : 1) * sizeof(V));
  AS_NOTE(3, (cap ? cap : 1) * sizeof(V));
  return r;
}
/* make `a` the root of its block */
static void arr_reroot(V a) {
  V local[32];
  V *stk = local;
  size_t n = 0, cap = 32;
  V cur = a;
  while (O(cur)->q != NULL) {
    if (n == cap) {
      V *g = (V *)malloc(2 * cap * sizeof(V));
      if (g == NULL) die("out of memory");
      memcpy(g, stk, n * sizeof(V));
      if (stk != local) free(stk);
      stk = g; cap *= 2;
    }
    stk[n++] = cur;
    cur = (V)O(cur)->q;
  }
  while (n > 0) {
    V d = stk[--n], r = cur;
    Obj *D = O(d), *R = O(r);
    uint64_t desc = D->n2;
    uint8_t *buf = R->p;
    uint64_t bufcap = R->n2;
    if (desc == ARR_TRUNC) {
      uint64_t k = R->n1 - D->n1;
      V *saved = (V *)gc_alloc((k ? k : 1) * sizeof(V));
      memcpy(saved, (V *)buf + D->n1, k * sizeof(V));
      R->n2 = ARR_EXT; R->p = (uint8_t *)saved;
    } else if (desc == ARR_EXT) {
      uint64_t k = D->n1 - R->n1;
      memcpy((V *)buf + R->n1, (V *)D->p, k * sizeof(V));
      R->n2 = ARR_TRUNC; R->p = NULL;
    } else {
      V now = ((V *)buf)[desc];
      ((V *)buf)[desc] = (V)D->p;
      R->n2 = desc; R->p = (uint8_t *)now;
    }
    R->q = (uint8_t *)d;
    D->p = buf; D->n2 = bufcap; D->q = NULL;
    cur = d;
  }
  if (stk != local) free(stk);
}
NRT_INL V *arr_items(V a) {
  if (O(a)->kind != K_ARR) outcome_stuck("primitive applied to a non-array");
  if (O(a)->q != NULL) arr_reroot(a);
  return (V *)O(a)->p;
}
NRT_INL uint64_t arr_len(V a) {
  if (O(a)->kind != K_ARR) outcome_stuck("primitive applied to a non-array");
  return O(a)->n1;
}

/* a function value applied to one argument: the generated code's convention f(arg, self) */
#define apply1(f, x) nrt_res(nrt_apply1((f), (x)))
#define apply2(f, a, b) nrt_res(nrt_apply2((f), (a), (b)))

V nrt_p_arrEmpty(void) { return arr_new(0); }
/* an array holding the n values at `items` (one allocation, not one per element) */
V nrt_arr_from(const V *items, uint64_t n) {
  V r = arr_new(n);
  if (n) memcpy(O(r)->p, items, n * sizeof(V));
  O(r)->n1 = n;
  return r;
}
NRT_INL V nrt_p_arrLen(V a) { return mk_int64((int64_t)arr_len(a)); }
NRT_INL V nrt_p_arrGet(V a, V i) {
  int64_t k = getidx(i);
  uint64_t n = arr_len(a);
  if (!(k >= 0 && (uint64_t)k < n)) failp(arr_oob);
  return arr_items(a)[k];
}
/* the version after `a` with the items `[a.len, a.len + extra)` of the block written: `a` becomes its difference */
static V arr_grown(V a, uint64_t newlen) {
  V r = obj(K_ARR);
  O(r)->n1 = newlen; O(r)->n2 = O(a)->n2; O(r)->p = O(a)->p;
  O(a)->n2 = ARR_TRUNC; O(a)->p = NULL; O(a)->q = (uint8_t *)r;
  return r;
}
V nrt_p_arrPush(V a, V x) {
  uint64_t n = arr_len(a);
  V r;
  (void)arr_items(a);
  if (n < O(a)->n2) {
    ((V *)O(a)->p)[n] = x;
    return arr_grown(a, n + 1);
  }
  r = arr_new(n < 4 ? 8 : 2 * n);
  if (n) memcpy(O(r)->p, O(a)->p, n * sizeof(V));
  ((V *)O(r)->p)[n] = x;
  O(r)->n1 = n + 1;
  return r;
}
V nrt_p_arrSet(V a, V i, V x) {
  int64_t k = getidx(i);
  uint64_t n = arr_len(a);
  V r;
  if (!(k >= 0 && (uint64_t)k < n)) failp(arr_oob);
  (void)arr_items(a);
  r = obj(K_ARR);
  O(r)->n1 = n; O(r)->n2 = O(a)->n2; O(r)->p = O(a)->p;
  O(a)->n2 = (uint64_t)k; O(a)->p = (uint8_t *)((V *)O(r)->p)[k]; O(a)->q = (uint8_t *)r;
  ((V *)O(r)->p)[k] = x;
  return r;
}
V nrt_p_arrMake(V len, V v) {
  int64_t n = getidx(len);
  V r;
  if (n < 0) failp(arr_neg);
  r = arr_new((uint64_t)n);
  for (int64_t i = 0; i < n; i++) ((V *)O(r)->p)[i] = v;
  O(r)->n1 = (uint64_t)n;
  return r;
}
V nrt_p_arrSlice(V a, V off, V len) {
  uint64_t n = arr_len(a);
  int64_t o = getidx(off), l = getidx(len);
  V r;
  if (!(o >= 0 && l >= 0 && (uint64_t)o + (uint64_t)l <= n)) failp(arr_oob);
  r = arr_new((uint64_t)l);
  if (l) memcpy(O(r)->p, arr_items(a) + o, (size_t)l * sizeof(V));
  O(r)->n1 = (uint64_t)l;
  return r;
}
/* fold a init f = f (... (f init a[0]) ...) a[n-1] */
V nrt_p_arrFold(V a, V init, V f) {
  uint64_t n = arr_len(a);
  V acc = init;
  for (uint64_t i = 0; i < n; i++) acc = apply2(f, acc, arr_items(a)[i]);
  return acc;
}
/* map a f = #[f a[0], ..., f a[n-1]] */
V nrt_p_arrMap(V a, V f) {
  uint64_t n = arr_len(a);
  V r = arr_new(n);
  for (uint64_t i = 0; i < n; i++) {
    V y = apply1(f, arr_items(a)[i]);
    ((V *)O(r)->p)[i] = y;
  }
  O(r)->n1 = n;
  return r;
}
/* resumption points of fold and map (continue at index i) */
V nrt_p_arrFoldK(V a, V f, V i, V acc) {
  int64_t k = getidx(i);
  uint64_t n = arr_len(a);
  if (k < 0) failp(arr_oob);
  for (uint64_t j = (uint64_t)k; j < n; j++) acc = apply2(f, acc, arr_items(a)[j]);
  return acc;
}
V nrt_p_arrMapK(V a, V f, V i, V out, V y) {
  int64_t k = getidx(i);
  uint64_t n = arr_len(a), m = arr_len(out), need, c;
  V r;
  if (k < 0) failp(arr_oob);
  need = m + 1 + (k < (int64_t)n ? n - (uint64_t)k : 0);
  (void)arr_items(out);
  if (need <= O(out)->n2) {
    /* the root of the output block: its next items are written in place */
    ((V *)O(out)->p)[m] = y;
    r = arr_grown(out, m + 1);
  } else {
    r = arr_new(need);
    if (m) memcpy(O(r)->p, O(out)->p, m * sizeof(V));
    ((V *)O(r)->p)[m] = y;
    O(r)->n1 = m + 1;
  }
  c = m + 1;
  for (uint64_t j = (uint64_t)k; j < n; j++) {
    V z = apply1(f, arr_items(a)[j]);
    (void)arr_items(r);
    ((V *)O(r)->p)[c++] = z;
  }
  O(r)->n1 = c;
  return r;
}

/* ---- effects: the authority plan (Noema.Authority, decided as Noema.Backend.hostPlan) ---- */

typedef struct { const uint8_t *p; uint64_t n; } Str;

/* a capability: kind code, scope tag (0 any, 1 unscoped, 2 path) and the path's components */
typedef struct { uint64_t kind; uint64_t tag; uint64_t ncomp; Str *comp; } Cap;
static Cap *caps = NULL;
static uint64_t ncaps = 0, capcap = 0;
static const char *fs_root = NULL;

/* The embedded authority manifest (WG-6427, Noema.Authority.manifestOf): the file capabilities the
 * program may ever be granted, installed by the program's prologue with the kind code or-ed with
 * NRT_MANIFEST_BIT.  It is never consulted to allow a request: only `caps` (the grants) is. */
#define NRT_MANIFEST_BIT 0x100u
static Cap *mcaps = NULL;
static uint64_t nmcaps = 0, mcapcap = 0;
static int auth_last_manifest = 0;

static Cap *cap_push(Cap **arr, uint64_t *n, uint64_t *cap, uint64_t kind, uint64_t tag) {
  if (*n == *cap) {
    *cap = *cap ? 2 * *cap : 8;
    *arr = (Cap *)realloc(*arr, *cap * sizeof(Cap));
    if (*arr == NULL) die("out of memory");
  }
  (*arr)[*n].kind = kind;
  (*arr)[*n].tag = tag;
  (*arr)[*n].ncomp = 0;
  (*arr)[*n].comp = NULL;
  return &(*arr)[(*n)++];
}

/* the kinds that name a native path (Noema.Authority.Kind.isFile): host.file.read .. readbegin, and
 * host.file.meta and host.file.list (33, 34; WG-6519) */
static int kind_is_file(uint64_t k) { return (k >= 24 && k <= 28) || k == 33 || k == 34; }
/* the network kinds (host.net.connect, listen, resolve): the C backend decides none of them */
static int kind_is_net(uint64_t k) { return k >= 10 && k <= 12; }

void nrt_auth_cap(uint64_t kind, uint64_t tag) {
  if (kind & NRT_MANIFEST_BIT) {
    cap_push(&mcaps, &nmcaps, &mcapcap, kind & ~(uint64_t)NRT_MANIFEST_BIT, tag);
    auth_last_manifest = 1;
    return;
  }
  /* WG-6427: a file or network grant arrives only from a switch, never compiled into the program */
  if (kind_is_file(kind) || kind_is_net(kind)) die("authority: a file or network grant cannot be compiled in; it comes from --allow-read, --allow-write or --allow-net");
  cap_push(&caps, &ncaps, &capcap, kind, tag);
  auth_last_manifest = 0;
}

void nrt_auth_comp(const uint8_t *p, uint64_t n) {
  Cap *c;
  if (auth_last_manifest) {
    if (nmcaps == 0) die("authority: component without a capability");
    c = &mcaps[nmcaps - 1];
  } else {
    if (ncaps == 0) die("authority: component without a capability");
    c = &caps[ncaps - 1];
  }
  c->comp = (Str *)realloc(c->comp, (c->ncomp + 1) * sizeof(Str));
  if (c->comp == NULL) die("out of memory");
  c->comp[c->ncomp].p = p;
  c->comp[c->ncomp].n = n;
  c->ncomp++;
}

/* Noema.Authority.Host: the kinds, in `Kind.all` order, and their operation names. Codes 10 to 13
 * are the network and tool kinds, which the backend refuses (NULL here); 14 to 21 are the window and
 * input kinds, decided by the window executor (noema_win.c, WG-6286). */
static const char *kind_ops[48] = {
  "host.console.write", "host.console.read", "host.clock.now", "host.random.u64",
  "host.fs.read", "host.fs.write", "host.fs.create", "host.fs.delete", "host.fs.list", "host.fs.meta",
  NULL, NULL, NULL, NULL,
  "host.window.open", "host.window.close", "host.window.title", "host.window.place", "host.window.info",
  "host.input.capture", "host.input.show", "host.input.poll", "host.window.restore", "host.window.present",
  /* 24 to 32: the file, stream and memory kinds (WG-6308) */
  "host.file.read", "host.file.write", "host.file.move", "host.file.remove", "host.file.readbegin",
  "host.file.readpoll", "host.stream.write", "host.mem.read", "host.mem.block",
  /* 33 and 34: metadata and listing of a native path (WG-6519); 35 to 39: unallocated */
  "host.file.meta", "host.file.list", NULL, NULL, NULL, NULL, NULL,
  /* 40 to 47: the GPU kinds (WG-6309) */
  "host.gpu.open", "host.gpu.close", "host.gpu.create", "host.gpu.destroy", "host.gpu.write",
  "host.gpu.submit", "host.gpu.present", "host.gpu.read" };

static int kind_of_op(const uint8_t *op, uint64_t n) {
  for (int k = 0; k < 48; k++)
    if (kind_ops[k] != NULL && strlen(kind_ops[k]) == n && memcmp(kind_ops[k], op, n) == 0) return k;
  return -1;
}

/* Noema.Authority.parsePath: components separated by `/` or `\`; a component is refused when empty,
 * when it contains `:`, a control character (below U+0020, U+007F), `* ? " < > |`, when it ends with
 * `.` or a space, or when its name before the first `.` (trailing spaces removed, ASCII upper case)
 * is a Windows device name (CON PRN AUX NUL COM1..9 LPT1..9, and their superscript digits). */
static int is_device_name(const uint8_t *c, uint64_t n) {
  static const char *names[] = { "CON", "PRN", "AUX", "NUL",
    "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "COM\xC2\xB9", "COM\xC2\xB2", "COM\xC2\xB3",
    "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9", "LPT\xC2\xB9", "LPT\xC2\xB2", "LPT\xC2\xB3" };
  uint64_t b = 0;
  char base[16];
  while (b < n && c[b] != '.') b++;
  while (b > 0 && c[b - 1] == ' ') b--;
  if (b >= sizeof base) return 0;
  for (uint64_t i = 0; i < b; i++) {
    uint8_t ch = c[i];
    if (ch >= 'a' && ch <= 'z') ch = (uint8_t)(ch - 32);
    base[i] = (char)ch;
  }
  base[b] = 0;
  for (size_t k = 0; k < sizeof names / sizeof names[0]; k++)
    if (strlen(names[k]) == b && memcmp(names[k], base, b) == 0) return 1;
  return 0;
}

static int comp_valid(const uint8_t *c, uint64_t n) {
  if (n == 0) return 0;
  for (uint64_t i = 0; i < n; i++) {
    uint8_t ch = c[i];
    if (ch == ':' || ch < 32 || ch == 127 || ch == '*' || ch == '?' || ch == '"' || ch == '<' || ch == '>' || ch == '|') return 0;
  }
  if (c[n - 1] == '.' || c[n - 1] == ' ') return 0;
  return !is_device_name(c, n);
}

/* On a refused component: its bytes in `bad`, returns 0. */
static int parse_path(const uint8_t *s, uint64_t n, Str **out, uint64_t *nout, Str *bad) {
  uint64_t cap = 4, k = 0, start = 0;
  Str *cs = (Str *)malloc(cap * sizeof(Str));
  if (cs == NULL) die("out of memory");
  for (uint64_t i = 0; i <= n; i++) {
    if (i == n || s[i] == '/' || s[i] == '\\') {
      Str c = { s + start, i - start };
      if (!comp_valid(c.p, c.n)) { *bad = c; free(cs); return 0; }
      if (k == cap) { cap *= 2; cs = (Str *)realloc(cs, cap * sizeof(Str)); if (cs == NULL) die("out of memory"); }
      cs[k++] = c;
      start = i + 1;
    }
  }
  *out = cs;
  *nout = k;
  return 1;
}

/* Noema.Authority.Scope.covers for a path subject: the scope's root is a prefix of the components */
static int within(const Str *root, uint64_t rn, const Str *cs, uint64_t n) {
  if (rn > n) return 0;
  for (uint64_t i = 0; i < rn; i++)
    if (root[i].n != cs[i].n || (root[i].n && memcmp(root[i].p, cs[i].p, root[i].n) != 0)) return 0;
  return 1;
}

/* Lean's String.quote (the repr of the refused component) */
static void quote_bytes(const Str *s, uint8_t **buf, uint64_t *len) {
  uint64_t cap = 2 * s->n + 3, k = 0;
  static const char hex[] = "0123456789abcdef";
  uint8_t *b = (uint8_t *)malloc(cap);
  if (b == NULL) die("out of memory");
  b[k++] = '"';
  for (uint64_t i = 0; i < s->n; i++) {
    uint8_t c = s->p[i];
    if (c == '\n') { b[k++] = '\\'; b[k++] = 'n'; }
    else if (c == '\t') { b[k++] = '\\'; b[k++] = 't'; }
    else if (c == '\\') { b[k++] = '\\'; b[k++] = '\\'; }
    else if (c == '"') { b[k++] = '\\'; b[k++] = '"'; }
    else if (c < 32 || c == 127) { b[k++] = '\\'; b[k++] = 'x'; b[k++] = (uint8_t)hex[c / 16]; b[k++] = (uint8_t)hex[c % 16]; }
    else b[k++] = c;
  }
  b[k++] = '"';
  *buf = b;
  *len = k;
}

static void deny(const uint8_t *op, uint64_t n, const char *reason) {
  outcome_denied(op, n, (const uint8_t *)reason, strlen(reason));
}

/* Noema.Authority.parseNative (WG-6426): a native absolute path is `D:` followed by a separator (D an
 * ASCII letter, case folded to lower case), or two separators (UNC), then components that are all
 * valid (`comp_valid`, as parsePath); a UNC path needs a server and a share.  The first component of
 * the result is the root marker "x:" or "//".  On refusal `*err` is the Lean message, or NULL when
 * `bad` names the refused component. */
static const uint8_t nat_unc_mark[2] = { '/', '/' };
static const uint8_t nat_drive_marks[26][2] = {
  {'a',':'},{'b',':'},{'c',':'},{'d',':'},{'e',':'},{'f',':'},{'g',':'},{'h',':'},{'i',':'},
  {'j',':'},{'k',':'},{'l',':'},{'m',':'},{'n',':'},{'o',':'},{'p',':'},{'q',':'},{'r',':'},
  {'s',':'},{'t',':'},{'u',':'},{'v',':'},{'w',':'},{'x',':'},{'y',':'},{'z',':'} };

static int nat_sep(uint8_t c) { return c == '/' || c == '\\'; }

static int parse_native(const uint8_t *s, uint64_t n, Str **out, uint64_t *nout, Str *bad, const char **err) {
  static const char *ABS = "native path must be absolute: a drive letter or UNC";
  uint64_t cap = 8, k = 0, start, i;
  int unc = 0;
  Str *cs;
  *err = NULL;
  if (n < 3) { *err = ABS; return 0; }
  if (s[1] == ':') {
    uint8_t d = s[0];
    if (!((d >= 'a' && d <= 'z') || (d >= 'A' && d <= 'Z'))) { *err = "a path with a colon must start with a drive letter"; return 0; }
    if (!nat_sep(s[2])) { *err = "drive-relative path refused: a drive letter must be followed by a separator"; return 0; }
    start = 3;
  } else if (nat_sep(s[0]) && nat_sep(s[1])) {
    unc = 1;
    start = 2;
  } else { *err = ABS; return 0; }
  cs = (Str *)malloc(cap * sizeof(Str));
  if (cs == NULL) die("out of memory");
  if (unc) { cs[0].p = nat_unc_mark; cs[0].n = 2; }
  else { uint8_t d = s[0]; cs[0].p = nat_drive_marks[(d >= 'a' ? d - 'a' : d - 'A')]; cs[0].n = 2; }
  k = 1;
  {
    uint64_t cstart = start;
    for (i = start; i <= n; i++) {
      if (i == n || nat_sep(s[i])) {
        Str c = { s + cstart, i - cstart };
        if (!comp_valid(c.p, c.n)) { *bad = c; free(cs); return 0; }
        if (k == cap) { cap *= 2; cs = (Str *)realloc(cs, cap * sizeof(Str)); if (cs == NULL) die("out of memory"); }
        cs[k++] = c;
        cstart = i + 1;
      }
    }
  }
  if (unc && k < 3) { *err = "UNC path needs a server and a share"; free(cs); return 0; }
  *out = cs;
  *nout = k;
  return 1;
}

/* The denial text of a refused native path, as Noema.Authority.subjectOf gives it. */
static void deny_native(const uint8_t *op, uint64_t n, const char *err, const Str *bad) {
  if (err != NULL) deny(op, n, err);
  else {
    uint8_t *q;
    uint64_t ql;
    uint8_t *msg;
    uint64_t mlen;
    const char *head = "rejected path component ";
    quote_bytes(bad, &q, &ql);
    mlen = strlen(head) + ql;
    msg = (uint8_t *)malloc(mlen + 1);
    memcpy(msg, head, strlen(head));
    memcpy(msg + strlen(head), q, ql);
    msg[mlen] = 0;
    outcome_denied(op, n, msg, mlen);
  }
}

/* ---- startup authority (WG-6427, Noema.Authority.Startup) ----
 *
 * The grants of a run come from the command line and from nowhere else: `--allow-read DIR`,
 * `--allow-write DIR` and `--allow-net HOST:PORT`.  No switch, no grant.  The switches are read
 * (syntax checked, `nrt_take_switches`) before the program's prologue has installed its embedded
 * authority manifest; the prologue's last call, `nrt_auth_done`, admits each switch against the
 * manifest, in order, and installs the grants of the admitted ones.  A switch that exceeds the
 * manifest ends the run before the program does anything, with exit code 15 and the named error
 * `authority-manifest-exceeded`.  The texts are those of `Noema.Authority.StartupError.render`. */

#define SW_READ 0
#define SW_WRITE 1
#define SW_NET 2
static const char *const sw_flag[3] = { "--allow-read", "--allow-write", "--allow-net" };
static const uint64_t sw_kinds_read[4] = { 24, 28, 33, 34 };
static const uint64_t sw_kinds_write[3] = { 25, 26, 27 };

static char sw_msg[4096];
static const char *sw_fail(const char *a, const char *b, const char *c, const char *d) {
  snprintf(sw_msg, sizeof sw_msg, "%s%s%s%s", a, b, c, d);
  return sw_msg;
}

/* a switch read from the command line, awaiting the manifest */
typedef struct { int sw; char *value; } Pending;
static Pending *pend = NULL;
static uint64_t npend = 0, pendcap = 0;
static int man_done = 0;

/* ---- Noema.Authority.parseNetGrant (the syntax of `--allow-net`) ---- */

static int ng_is_digit(uint8_t c) { return c >= '0' && c <= '9'; }

/* parseIPv4: four fields, each a canonical decimal 0 to 255 */
static int ng_ipv4(const char *t) {
  int fields = 0;
  const char *p = t;
  for (;;) {
    const char *q = p;
    unsigned long v = 0;
    size_t len;
    while (*q && *q != '.') { if (!ng_is_digit((uint8_t)*q)) return 0; if (v < 1000) v = v * 10 + (unsigned)(*q - '0'); q++; }
    len = (size_t)(q - p);
    if (len == 0 || v > 255 || (len > 1 && *p == '0')) return 0;
    fields++;
    if (*q == 0) break;
    p = q + 1;
  }
  return fields == 4;
}

static int ng_valid_label(const char *p, size_t n) {
  if (n == 0 || n > 63) return 0;
  for (size_t i = 0; i < n; i++) {
    char c = p[i];
    if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-')) return 0;
  }
  return p[0] != '-' && p[n - 1] != '-';
}

/* parseHost: 1 a host name, 2 an IPv4 literal, 3 an IPv6 literal; 0 refused, `*why` the text */
static int ng_host(const char *s, const char **why) {
  char t[512];
  size_t n = strlen(s), i;
  if (n >= sizeof t) {
    const char *l = strrchr(s, '.');
    l = l ? l + 1 : s;
    *why = s[0] == '[' ? "malformed IPv6 literal"
         : ng_is_digit((uint8_t)l[0]) ? "numeric host is not a canonical dotted-quad IPv4 literal" : "invalid host name";
    return 0;
  }
  for (i = 0; i < n; i++) t[i] = (s[i] >= 'A' && s[i] <= 'Z') ? (char)(s[i] + 32) : s[i];
  t[n] = 0;
  if (n == 0) { *why = "empty host"; return 0; }
  if (t[0] == '[') {
    int colon = 0, ok = n >= 2 && t[n - 1] == ']';
    if (ok) {
      size_t inner = n - 2;
      for (i = 1; i + 1 < n; i++) {
        char c = t[i];
        if (c == ':') colon = 1;
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || c == ':' || c == '.')) ok = 0;
      }
      if (!colon || inner > 45) ok = 0;
    }
    if (!ok) { *why = "malformed IPv6 literal"; return 0; }
    return 3;
  }
  {
    const char *last = strrchr(t, '.');
    last = last ? last + 1 : t;
    if (ng_is_digit((uint8_t)last[0])) {
      if (!ng_ipv4(t)) { *why = "numeric host is not a canonical dotted-quad IPv4 literal"; return 0; }
      return 2;
    }
    if (n <= 253) {
      const char *p = t;
      int ok = 1;
      for (;;) {
        const char *q = strchr(p, '.');
        size_t len = q ? (size_t)(q - p) : strlen(p);
        if (!ng_valid_label(p, len)) { ok = 0; break; }
        if (!q) break;
        p = q + 1;
      }
      if (ok) return 1;
    }
    *why = "invalid host name";
    return 0;
  }
}

/* Noema.Authority.parseNetGrant: NULL when `s` is a well-formed HOST:PORT, else the Lean message */
static const char *ng_parse(const char *s) {
  char host[512];
  const char *port;
  size_t hn;
  const char *why = NULL;
  if (s[0] == '[') {
    const char *e = strstr(s, "]:");
    if (e == NULL || strstr(e + 2, "]:") != NULL) return "expected HOST:PORT";
    hn = (size_t)(e - s) + 1;
    port = e + 2;
  } else {
    const char *c = strchr(s, ':');
    if (c == NULL || strchr(c + 1, ':') != NULL) return "expected HOST:PORT";
    hn = (size_t)(c - s);
    port = c + 1;
  }
  {
    size_t pl = strlen(port), i;
    unsigned long v = 0;
    int ok = pl > 0 && pl <= 5 && !(pl > 1 && port[0] == '0');
    for (i = 0; ok && i < pl; i++) { if (!ng_is_digit((uint8_t)port[i])) ok = 0; else v = v * 10 + (unsigned)(port[i] - '0'); }
    if (!ok || v < 1 || v > 65535) return "port must be a decimal number from 1 to 65535";
  }
  if (hn >= sizeof host) return "invalid host name";
  memcpy(host, s, hn);
  host[hn] = 0;
  if (host[0] == '*' && host[1] == '.') {
    if (ng_host(host + 2, &why) != 1) return "a wildcard host must be *.name";
    return NULL;
  }
  return ng_host(host, &why) ? NULL : why;
}

/* ---- the manifest ---- */

/* a manifest capability of `kind` (any scope) mentions the kind */
static int man_has_kind(uint64_t kind) {
  for (uint64_t i = 0; i < nmcaps; i++) if (mcaps[i].kind == kind) return 1;
  return 0;
}

/* Noema.Authority.Capability.within for a path root `cs`: some manifest capability of the kind is
 * `any`, or a path whose root is a prefix of `cs` */
static int man_covers(uint64_t kind, const Str *cs, uint64_t n) {
  for (uint64_t i = 0; i < nmcaps; i++) {
    if (mcaps[i].kind != kind) continue;
    if (mcaps[i].tag == 0) return 1;
    if (mcaps[i].tag == 2 && within(mcaps[i].comp, mcaps[i].ncomp, cs, n)) return 1;
  }
  return 0;
}

/* The grant of one kind on the root `cs`: installed in `caps` */
static void grant_root(uint64_t kind, const Str *cs, uint64_t nc) {
  Cap *c = cap_push(&caps, &ncaps, &capcap, kind, 2);
  c->comp = (Str *)malloc(nc * sizeof(Str));
  if (c->comp == NULL) die("out of memory");
  for (uint64_t i = 0; i < nc; i++) {
    uint8_t *copy = (uint8_t *)malloc(cs[i].n + 1);
    if (copy == NULL) die("out of memory");
    memcpy(copy, cs[i].p, cs[i].n);
    c->comp[i].p = copy;
    c->comp[i].n = cs[i].n;
  }
  c->ncomp = nc;
}

/* the refusal of a switch that exceeds the manifest (Noema.Authority.StartupError.exceedsManifest) */
static const char *exceeds_msg(const Pending *s) {
  snprintf(sw_msg, sizeof sw_msg,
           "authority-manifest-exceeded: %s %s asks for more than this executable's authority manifest allows",
           sw_flag[s->sw], s->value);
  return sw_msg;
}

/* Noema.Authority.admit and the installation of one switch.  NULL: admitted and installed; else the
 * error text.  A capability of a kind the manifest never mentions is dropped; every other one must
 * lie within the manifest, and at least one must remain. */
static const char *apply_switch(const Pending *s) {
  Str *cs = NULL;
  uint64_t nc = 0, kept = 0;
  Str bad;
  const char *err;
  const uint64_t *kinds = s->sw == SW_READ ? sw_kinds_read : sw_kinds_write;
  uint64_t nk = s->sw == SW_READ ? 4 : 3;
  int within_all = 1;
  /* the C backend decides no network operation: its manifest holds no network capability */
  if (s->sw == SW_NET) return exceeds_msg(s);
  if (!parse_native((const uint8_t *)s->value, strlen(s->value), &cs, &nc, &bad, &err)) return exceeds_msg(s);
  for (uint64_t i = 0; i < nk; i++) {
    if (!man_has_kind(kinds[i])) continue;
    kept++;
    if (!man_covers(kinds[i], cs, nc)) within_all = 0;
  }
  if (within_all && kept > 0)
    for (uint64_t i = 0; i < nk; i++) if (man_has_kind(kinds[i])) grant_root(kinds[i], cs, nc);
  free(cs);
  return within_all && kept > 0 ? NULL : exceeds_msg(s);
}

static void pend_push(int sw, const char *value) {
  if (npend == pendcap) {
    pendcap = pendcap ? 2 * pendcap : 4;
    pend = (Pending *)realloc(pend, pendcap * sizeof(Pending));
    if (pend == NULL) die("out of memory");
  }
  pend[npend].sw = sw;
  pend[npend].value = (char *)malloc(strlen(value) + 1);
  if (pend[npend].value == NULL) die("out of memory");
  strcpy(pend[npend].value, value);
  npend++;
}

/* The syntax of one switch: NULL when well formed, else the Lean message (Noema.Authority.switchGrants) */
static char syn_msg[1024];
static const char *switch_syntax(int sw, const char *value) {
  Str *cs = NULL;
  uint64_t nc = 0;
  Str bad;
  const char *err = NULL;
  uint8_t *q;
  uint64_t ql;
  if (sw == SW_NET) return ng_parse(value);
  if (parse_native((const uint8_t *)value, strlen(value), &cs, &nc, &bad, &err)) { free(cs); return NULL; }
  if (err != NULL) return err;
  quote_bytes(&bad, &q, &ql);
  snprintf(syn_msg, sizeof syn_msg, "rejected path component %.*s", (int)ql, (const char *)q);
  free(q);
  return syn_msg;
}

/* The embedded manifest as text (Noema.Authority.Policy.render): the capabilities it holds, in order */
static void print_caps(FILE *f, const Cap *cs, uint64_t n) {
  fputc('[', f);
  for (uint64_t i = 0; i < n; i++) {
    if (i) fputc(',', f);
    fprintf(f, "{\"op\":\"%s\",\"scope\":", kind_ops[cs[i].kind]);
    if (cs[i].tag == 0) fputs("{\"any\":true}", f);
    else if (cs[i].tag == 1) fputs("{\"unscoped\":true}", f);
    else {
      fputs("{\"path\":\"", f);
      for (uint64_t j = 0; j < cs[i].ncomp; j++) {
        if (j) fputc('/', f);
        fwrite(cs[i].comp[j].p, 1, (size_t)cs[i].comp[j].n, f);
      }
      fputs("\"}", f);
    }
    fputc('}', f);
  }
  fputc(']', f);
}

static int print_authority = 0;

/* The last call of the program's prologue: the manifest is complete, so every switch read so far is
 * admitted against it (or the run ends), and later switches are admitted as they arrive. */
/* The broker (WG-6429, `noema_broker.c`) learns what the run is admitted to before the run starts: it
 * makes the program's prologue run up to this call and no further.  The prologue only registers the
 * manifest (`nrt_auth_cap`, `nrt_auth_comp`); `nrt_auth_done` is its last call, so no program code has
 * run when the broker takes over.  The switches that were admitted are kept, in order, for the broker. */
static jmp_buf broker_jb;
static int broker_mode = 0;
static Pending *adm = NULL;
static uint64_t nadm = 0, admcap = 0;

static void adm_push(const Pending *p) {
  if (nadm == admcap) {
    admcap = admcap ? 2 * admcap : 4;
    adm = (Pending *)realloc(adm, admcap * sizeof(Pending));
    if (adm == NULL) die("out of memory");
  }
  adm[nadm++] = *p;
}

/* Runs `prologue` (which ends in `nrt_auth_done`) with the broker taking over there: 1 when it did,
 * 0 when the prologue returned without reaching `nrt_auth_done`. */
int nrt_broker_prologue(void (*prologue)(void)) {
  broker_mode = 1;
  if (setjmp(broker_jb) == 0) {
    prologue();
    return 0;
  }
  return 1;
}

/* the switches admitted against the manifest: `sw` 0 read, 1 write, 2 net; `*value` the directory or host:port */
int nrt_adm_count(void) { return (int)nadm; }
int nrt_adm_get(int i, int *sw, const char **value) {
  if (i < 0 || (uint64_t)i >= nadm) return 0;
  *sw = adm[i].sw;
  *value = adm[i].value;
  return 1;
}

/* Does the manifest hold a window or input kind (14 to 21, decided by the window executor)?  Such a run
 * creates windows, which the broker's sandbox profile then allows (WG-6429). */
int nrt_manifest_has_window(void) {
  for (uint64_t k = 14; k <= 21; k++) if (man_has_kind(k)) return 1;
  return 0;
}

int nrt_grants_ready(void) { return man_done; }

void nrt_auth_done(void) {
  man_done = 1;
  if (print_authority) {
    fputs("{\"authorityManifest\":", stdout);
    print_caps(stdout, mcaps, nmcaps);
    fputs("}\n", stdout);
    fflush(stdout);
    nrt_exit(0);
  }
  for (uint64_t i = 0; i < npend; i++) {
    const char *e = apply_switch(&pend[i]);
    if (e != NULL) { fprintf(stderr, "noema runtime: %s\n", e); fflush(stderr); nrt_exit(15); }
    adm_push(&pend[i]);
  }
  npend = 0;
  if (broker_mode) longjmp(broker_jb, 1);
}

/* Drops everything a program installed (a batch of programs in one process starts each one afresh). */
void nrt_authority_reset(void) {
  ncaps = 0;
  nmcaps = 0;
  npend = 0;
  man_done = 0;
  auth_last_manifest = 0;
}

/* The grants of the grant set, as text (the same rendering as the manifest). */
void nrt_print_grants(FILE *f) { print_caps(f, caps, ncaps); }

/* The switch of an embedding host (`noema_fx_allow_read`, a library build): the same admission. */
static int nrt_allow(int sw, const char *dir) {
  Pending p;
  if (switch_syntax(sw, dir) != NULL) return 0;
  if (!man_done) { pend_push(sw, dir); return 1; }
  p.sw = sw;
  p.value = (char *)dir;
  {
    const char *e = apply_switch(&p);
    if (e != NULL) { fprintf(stderr, "noema runtime: %s\n", e); return 0; }
  }
  return 1;
}

/* `--allow-read DIR`: host.file.read (24), host.file.readbegin (28), host.file.meta (33) and
 * host.file.list (34) under DIR. */
int nrt_allow_read(const char *dir) { return nrt_allow(SW_READ, dir); }
/* `--allow-write DIR`: host.file.write (25), move (26) and remove (27) under DIR. */
int nrt_allow_write(const char *dir) { return nrt_allow(SW_WRITE, dir); }

/* Consume the access switches of a command line (Noema.Authority.parseArgs): `--allow-read DIR`,
 * `--allow-write DIR`, `--allow-net HOST:PORT` (each may repeat), and `--print-authority` (print the
 * embedded manifest and exit).  Any other `--allow-` argument is refused; the other arguments are
 * kept in order.  Returns NULL or the text of the first refused switch; `*argc` is the new count. */
const char *nrt_take_switches(int *argc, char **argv) {
  int out = 1;
  for (int i = 1; i < *argc; i++) {
    int sw = -1;
    for (int k = 0; k < 3; k++) if (strcmp(argv[i], sw_flag[k]) == 0) sw = k;
    if (sw >= 0) {
      const char *why;
      if (i + 1 >= *argc) return sw_fail(sw_flag[sw], " needs a value", "", "");
      i++;
      why = switch_syntax(sw, argv[i]);
      if (why != NULL) {
        snprintf(sw_msg, sizeof sw_msg, "%s %s: %s", sw_flag[sw], argv[i], why);
        return sw_msg;
      }
      if (!man_done) pend_push(sw, argv[i]);
      else if (!nrt_allow(sw, argv[i])) return "authority-manifest-exceeded";
#ifdef NOEMA_TEL
    } else if (strcmp(argv[i], "--telemetry") == 0 || strcmp(argv[i], "--telemetry-hz") == 0) {
      /* WG-6472: the trace file (it must lie under an --allow-write directory; checked when telemetry starts) and the sampling rate */
      if (i + 1 >= *argc) return sw_fail(argv[i], " needs a value", "", "");
      if (argv[i][11] == 0) ntel_set_path(argv[i + 1]); else { uint32_t hz = 0; const char *q = argv[i + 1]; while (*q >= '0' && *q <= '9' && hz < 1000000u) hz = hz * 10u + (uint32_t)(*q++ - '0'); ntel_set_hz(hz); }
      i++;
#endif
    } else if (strncmp(argv[i], "--allow-", 8) == 0) {
      return sw_fail("unknown access switch ", argv[i], "", "");
    } else if (strcmp(argv[i], "--print-authority") == 0) {
      print_authority = 1;
    } else argv[out++] = argv[i];
  }
  *argc = out;
  return NULL;
}

/* window and input argument shapes (Noema.Authority.rawSubject, all unit subjects): the type name,
 * the constructor's arity and the field kinds ('s' string, 'i' integer, 'b' boolean, 'u' unit) */
static int con_shape(V arg, const char *ty, uint64_t arity, const char *kinds) {
  Obj *o = O(arg);
  if (o->kind != K_CON || strcmp((const char *)o->q, ty) != 0 || o->n1 != 0 || o->n2 != arity) return 0;
  for (uint64_t i = 0; i < arity; i++) {
    Obj *f = O(((V *)o->p)[i]);
    char want = kinds[i];
    if (want == 's' && f->kind != K_STR) return 0;
    if (want == 'i' && !(f->kind == K_LIT && f->n1 == LK_INT)) return 0;
    if (want == 'b' && f->kind != K_BYTES) return 0;
  }
  return 1;
}

static int win_shape(int k, V arg) {
  Obj *o = O(arg);
  switch (k) {
  case 14: return con_shape(arg, "host.WindowOpen", 3, "sii");
  case 15: return o->kind == K_LIT && o->n1 == LK_INT;
  case 16: return con_shape(arg, "host.WindowTitle", 2, "is");
  case 17: return con_shape(arg, "host.WindowPlace", 6, "iiiiii");
  case 18: return o->kind == K_LIT && o->n1 == LK_INT;
  case 19: return con_shape(arg, "host.InputCapture", 2, "ii");
  case 20: return o->kind == K_LIT && o->n1 == LK_BOOL;
  case 21: return o->kind == K_LIT && o->n1 == LK_UNIT;
  case 22: return con_shape(arg, "host.WindowRestore", 5, "iiiii");
  case 23: return con_shape(arg, "host.WindowPresent", 4, "iiib");
  default: return 0;
  }
}

/* GPU request shapes (Noema.Authority.rawSubject, WG-6309): every GPU kind's subject is the unit. */
static int gpu_shape(int k, V arg) {
  Obj *o = O(arg);
  switch (k) {
  case 40: case 41: return o->kind == K_LIT && o->n1 == LK_INT;
  case 42: return con_shape(arg, "host.GpuCreate", 3, "iib");
  case 43: return con_shape(arg, "host.GpuDestroy", 2, "ii");
  case 44: return con_shape(arg, "host.GpuWrite", 4, "iiib");
  case 45: return con_shape(arg, "host.GpuSubmit", 2, "ib");
  case 46: return con_shape(arg, "host.GpuPresent", 3, "iii");
  case 47: return con_shape(arg, "host.GpuRead", 4, "iiii");
  default: return 0;
  }
}

/* The GPU executor (WG-6309): linked as a separate file after this one (the Vulkan shim
 * codegen/runtime/noema_fx_vk.c is its mechanism).  The function is weak so that a runtime text
 * without an executor still links: the GPU kinds are then authorized and answered by a refusal. */
V ngpu_execute(int k, V arg) __attribute__((weak));

/* file and stream executor (WG-6308): codegen/runtime/noema_fx_file.c, appended after this file. The
 * functions are weak so that a runtime text without it still links: those kinds are then refused. */
V nfx_execute(int k, V arg) __attribute__((weak));
int nfx_shape(int k, V arg) __attribute__((weak));

/* the operation's argument shape (Noema.Authority.rawSubject): 1 unit, 2 path (with its string),
 * 3 native path (WG-6426: host.file.read, write, remove, readbegin, meta, list; the string in `p`), 4 two native
 * paths (host.file.move; the second in `p2`) */
static int raw_subject(int k, V arg, const uint8_t **p, uint64_t *pn, const uint8_t **p2, uint64_t *pn2) {
  Obj *o = O(arg);
  if (k >= 40) return gpu_shape(k, arg) ? 1 : 0;
  if (k >= 24) {
    if (nfx_shape == NULL || !nfx_shape(k, arg)) return 0;
    switch (k) {
    case 24: case 25: { V *fs = (V *)o->p; *p = O(fs[0])->p; *pn = O(fs[0])->n1; return 3; }
    case 28: { V *fs = (V *)o->p; *p = O(fs[1])->p; *pn = O(fs[1])->n1; return 3; }
    case 33: { V *fs = (V *)o->p; *p = O(fs[0])->p; *pn = O(fs[0])->n1; return 3; }
    case 27: case 34: *p = o->p; *pn = o->n1; return 3;
    case 26: { V *fs = (V *)o->p; *p = O(fs[0])->p; *pn = O(fs[0])->n1; *p2 = O(fs[1])->p; *pn2 = O(fs[1])->n1; return 4; }
    default: return 1;
    }
  }
  if (k >= 14) return win_shape(k, arg) ? 1 : 0;
  switch (k) {
    case 0: if (o->kind == K_STR) return 1; return 0;
    case 1: case 2: case 3:
      if (o->kind == K_LIT && o->n1 == LK_UNIT) return 1;
      return 0;
    case 5:
      if (o->kind == K_CON && strcmp((const char *)o->q, "host.FsWrite") == 0 && o->n1 == 0 && o->n2 == 2) {
        V *fs = (V *)o->p;
        if (O(fs[0])->kind == K_STR && O(fs[1])->kind == K_STR) { *p = O(fs[0])->p; *pn = O(fs[0])->n1; return 2; }
      }
      return 0;
    default:
      if (o->kind == K_STR) { *p = o->p; *pn = o->n1; return 2; }
      return 0;
  }
}

/* the root joined with the components, as a NUL-terminated path (the host's `resolve`) */
static char *resolve_path(const Str *cs, uint64_t nc) {
  size_t total = strlen(fs_root) + 2;
  char *out;
  for (uint64_t i = 0; i < nc; i++) total += cs[i].n + 1;
  out = (char *)malloc(total);
  if (out == NULL) die("out of memory");
  strcpy(out, fs_root);
  for (uint64_t i = 0; i < nc; i++) {
    strcat(out, "/");
    strncat(out, (const char *)cs[i].p, cs[i].n);
  }
  return out;
}

static void write_bytes_file(const char *path, const uint8_t *d, uint64_t n, const uint8_t *op, uint64_t opn) {
  FILE *f = fopen(path, "wb");
  if (f == NULL) outcome_hosterr(op, opn, strerror(errno));
  if (n && fwrite(d, 1, n, f) != n) { fclose(f); outcome_hosterr(op, opn, "write failed"); }
  fclose(f);
}

/* a line of standard input without its trailing CR and LF characters (Rt.execHost) */
static V console_read_line(void) {
  uint64_t cap = 128, n = 0;
  int ch;
  uint8_t *buf = (uint8_t *)malloc(cap);
  if (buf == NULL) die("out of memory");
  while ((ch = getchar()) != EOF && ch != '\n') {
    if (n == cap) { cap *= 2; buf = (uint8_t *)realloc(buf, cap); if (buf == NULL) die("out of memory"); }
    buf[n++] = (uint8_t)ch;
  }
  while (n > 0 && (buf[n - 1] == '\r' || buf[n - 1] == '\n')) n--;
  return nrt_mk_str(buf, n);
}

static int cmp_names(const void *a, const void *b) { return strcmp(*(char *const *)a, *(char *const *)b); }

/* the names of a directory's entries, sorted, joined by LF (Rt.execHost, fsList) */
NX_EXEC static V fs_list_dir(const uint8_t *op, uint64_t opn, const char *dir) {
  char *pat = (char *)malloc(strlen(dir) + 3);
  struct _finddata_t fd;
  intptr_t h;
  char **names = NULL;
  uint64_t cnt = 0, cap = 0, total = 0;
  uint8_t *out;
  if (pat == NULL) die("out of memory");
  strcpy(pat, dir);
  strcat(pat, "/*");
  h = _findfirst(pat, &fd);
  if (h == -1) outcome_hosterr(op, opn, "directory not found");
  do {
    if (strcmp(fd.name, ".") == 0 || strcmp(fd.name, "..") == 0) continue;
    if (cnt == cap) { cap = cap ? 2 * cap : 8; names = (char **)realloc(names, cap * sizeof(char *)); }
    names[cnt] = strdup(fd.name);
    total += strlen(fd.name) + 1;
    cnt++;
  } while (_findnext(h, &fd) == 0);
  _findclose(h);
  free(pat);
  if (cnt) qsort(names, cnt, sizeof(char *), cmp_names);
  out = (uint8_t *)malloc(total + 1);
  if (out == NULL) die("out of memory");
  {
    uint64_t k = 0;
    for (uint64_t i = 0; i < cnt; i++) {
      size_t l = strlen(names[i]);
      if (i) out[k++] = '\n';
      memcpy(out + k, names[i], l);
      k += l;
      free(names[i]);
    }
    out[k] = 0;
    free(names);
    return nrt_mk_str(out, k);
  }
}

static V execute(int k, const uint8_t *op, uint64_t opn, V arg, int subj, const Str *cs, uint64_t nc) {
  (void)subj;
  switch (k) {
    case 0: {
      uint64_t n;
      const uint8_t *s = strbytes(arg, &n);
      if (n) fwrite(s, 1, n, stdout);
      fflush(stdout);
      return nrt_mk_unit();
    }
    case 1: return console_read_line();
    case 2: {
      struct timespec ts;
      timespec_get(&ts, TIME_UTC);
      return mk_int64((int64_t)ts.tv_sec * 1000 + (int64_t)(ts.tv_nsec / 1000000));
    }
    case 3: {
      unsigned int hi = 0, lo = 0;
      rand_s(&hi);
      rand_s(&lo);
      return mk_u(LK_U64, ((uint64_t)hi << 32) | lo);
    }
    default: break;
  }
  if (fs_root == NULL) outcome_hosterr(op, opn, "no filesystem root supplied");
  {
    char *path = resolve_path(cs, nc);
    switch (k) {
      case 4: {
        FILE *f = fopen(path, "rb");
        uint8_t *buf;
        long len;
        size_t got;
        if (f == NULL) outcome_hosterr(op, opn, strerror(errno));
        fseek(f, 0, SEEK_END);
        len = ftell(f);
        fseek(f, 0, SEEK_SET);
        buf = (uint8_t *)malloc((size_t)len + 1);
        if (buf == NULL) die("out of memory");
        got = fread(buf, 1, (size_t)len, f);
        fclose(f);
        if (!utf8_valid(buf, got)) outcome_hosterr(op, opn, "stream did not contain valid UTF-8");
        return nrt_mk_str(buf, got);
      }
      case 5: {
        const uint8_t *d;
        uint64_t dn;
        if (!(O(arg)->kind == K_CON)) outcome_stuck("host request argument");
        d = O(((V *)O(arg)->p)[1])->p;
        dn = O(((V *)O(arg)->p)[1])->n1;
        write_bytes_file(path, d, dn, op, opn);
        return nrt_mk_unit();
      }
      case 6: {
        int fdsc = _open(path, _O_CREAT | _O_EXCL | _O_WRONLY | _O_BINARY, _S_IREAD | _S_IWRITE);
        if (fdsc == -1) outcome_hosterr(op, opn, strerror(errno));
        _close(fdsc);
        return nrt_mk_unit();
      }
      case 7:
        if (remove(path) != 0) outcome_hosterr(op, opn, strerror(errno));
        return nrt_mk_unit();
      case 8: return fs_list_dir(op, opn, path);
      case 9: {
        struct stat st;
        if (stat(path, &st) != 0) outcome_hosterr(op, opn, strerror(errno));
        return mk_int64((int64_t)st.st_size);
      }
      default: break;
    }
  }
  outcome_stuck("unknown host operation");
  return NULL;
}

/* ---- window and input (WG-6286): the window executor is codegen/runtime/noema_win.c, concatenated
 * after this file. It is mechanism only; placement, DPI and capture are Noema definitions. */
int64_t nwin_open(const uint8_t *title, uint64_t tn, int64_t width, int64_t height);
int nwin_close(int64_t h);
int nwin_title(int64_t h, const uint8_t *t, uint64_t tn);
int nwin_place(int64_t h, int64_t x, int64_t y, int64_t width, int64_t height, int64_t style);
int nwin_info(int64_t h, int64_t out[16]);
int nwin_capture(int64_t h, int64_t mode);
void nwin_show(int visible);
char *nwin_poll(uint64_t *n);
int nwin_seed(int64_t h, int64_t l, int64_t t, int64_t r, int64_t b);
int nwin_present(int64_t h, int64_t width, int64_t height, const uint8_t *pixels, uint64_t n);

static void window_status(int rc, const uint8_t *op, uint64_t opn) {
  if (rc == -1) outcome_hosterr(op, opn, "no such window");
  if (rc == -2) outcome_hosterr(op, opn, "invalid window argument");
}

/* an allowed window or input request (the kinds 14 to 21 of Noema.Authority.Kind.all) */
static V window_execute(int k, const uint8_t *op, uint64_t opn, V arg) {
  switch (k) {
  case 14: {
    V *fs = (V *)O(arg)->p;
    return nrt_mk_int(nwin_open(O(fs[0])->p, O(fs[0])->n1, (int64_t)O(fs[1])->n2, (int64_t)O(fs[2])->n2));
  }
  case 15:
    window_status(nwin_close((int64_t)O(arg)->n2), op, opn);
    return nrt_mk_unit();
  case 16: {
    V *fs = (V *)O(arg)->p;
    window_status(nwin_title((int64_t)O(fs[0])->n2, O(fs[1])->p, O(fs[1])->n1), op, opn);
    return nrt_mk_unit();
  }
  case 17: {
    V *fs = (V *)O(arg)->p;
    window_status(nwin_place((int64_t)O(fs[0])->n2, (int64_t)O(fs[1])->n2, (int64_t)O(fs[2])->n2,
                             (int64_t)O(fs[3])->n2, (int64_t)O(fs[4])->n2, (int64_t)O(fs[5])->n2), op, opn);
    return nrt_mk_unit();
  }
  case 18: {
    int64_t out[16];
    V fields[16];
    int i;
    window_status(nwin_info((int64_t)O(arg)->n2, out), op, opn);
    for (i = 0; i < 16; i++) fields[i] = nrt_mk_int(out[i]);
    return nrt_con(0, (const uint8_t *)"host.WindowInfo", 16, fields);
  }
  case 19: {
    V *fs = (V *)O(arg)->p;
    window_status(nwin_capture((int64_t)O(fs[0])->n2, (int64_t)O(fs[1])->n2), op, opn);
    return nrt_mk_unit();
  }
  case 20:
    nwin_show(O(arg)->n2 ? 1 : 0);
    return nrt_mk_unit();
  case 21: {
    uint64_t n = 0;
    char *text = nwin_poll(&n);
    V r;
    if (text == NULL) return mk_str_copy((const uint8_t *)"", 0);
    r = mk_str_copy((const uint8_t *)text, n);
    free(text);
    return r;
  }
  case 22: {
    V *fs = (V *)O(arg)->p;
    window_status(nwin_seed((int64_t)O(fs[0])->n2, (int64_t)O(fs[1])->n2, (int64_t)O(fs[2])->n2,
                            (int64_t)O(fs[3])->n2, (int64_t)O(fs[4])->n2), op, opn);
    return nrt_mk_unit();
  }
  case 23: {
    V *fs = (V *)O(arg)->p;
    uint64_t n = 0;
    const uint8_t *px = bytesof(fs[3], &n);
    window_status(nwin_present((int64_t)O(fs[0])->n2, (int64_t)O(fs[1])->n2, (int64_t)O(fs[2])->n2, px, n),
                  op, opn);
    return nrt_mk_unit();
  }
  default:
    outcome_stuck("unknown host operation");
    return NULL;
  }
}

/* `perform op v` (Noema.Backend.hostPlan): authority first, then the action; denials and host errors
 * end the run with their structured outcome. */
NX_EXEC V nrt_perform(const uint8_t *op, uint64_t n, V arg) {
  int k;
  int shape;
  const uint8_t *p = NULL, *p2 = NULL;
  uint64_t pn = 0, pn2 = 0;
  Str *cs = NULL, *cs2 = NULL;
  uint64_t nc = 0, nc2 = 0;
  Str bad;
  const char *nerr = NULL;
  int allowed = 0;
  if (!(n >= 5 && memcmp(op, "host.", 5) == 0)) deny(op, n, "not a host operation");
  k = kind_of_op(op, n);
  if (k < 0) deny(op, n, "unknown host operation");
  shape = raw_subject(k, arg, &p, &pn, &p2, &pn2);
  if (shape == 0) deny(op, n, "malformed host request argument");
  if (shape == 2) {
    if (!parse_path(p, pn, &cs, &nc, &bad)) {
      uint8_t *q;
      uint64_t ql;
      uint8_t *msg;
      uint64_t mlen;
      const char *head = "rejected path component ";
      quote_bytes(&bad, &q, &ql);
      mlen = strlen(head) + ql;
      msg = (uint8_t *)malloc(mlen + 1);
      memcpy(msg, head, strlen(head));
      memcpy(msg + strlen(head), q, ql);
      msg[mlen] = 0;
      outcome_denied(op, n, msg, mlen);
    }
  }
  if (shape == 3 || shape == 4) {
    if (!parse_native(p, pn, &cs, &nc, &bad, &nerr)) deny_native(op, n, nerr, &bad);
    if (shape == 4 && !parse_native(p2, pn2, &cs2, &nc2, &bad, &nerr)) deny_native(op, n, nerr, &bad);
  }
  for (uint64_t c = 0; c < ncaps && !allowed; c++) {
    Cap *cap = &caps[c];
    if (cap->kind != (uint64_t)k) continue;
    if (cap->tag == 0) allowed = 1;
    else if (cap->tag == 1 && shape == 1) allowed = 1;
    else if (cap->tag == 2 && shape == 2 && within(cap->comp, cap->ncomp, cs, nc)) allowed = 1;
    else if (cap->tag == 2 && shape == 3 && within(cap->comp, cap->ncomp, cs, nc)) allowed = 1;
    else if (cap->tag == 2 && shape == 4 && within(cap->comp, cap->ncomp, cs, nc) &&
             within(cap->comp, cap->ncomp, cs2, nc2)) allowed = 1;
  }
  if (shape == 3 || shape == 4) { free(cs); free(cs2); cs = NULL; cs2 = NULL; }
  if (!allowed) deny(op, n, "not authorized by requested, permitted and granted authority");
  if (k >= 40) {
    if (ngpu_execute == NULL) failp("host.gpu: no GPU executor is linked into this program");
    return ngpu_execute(k, arg);
  }
  if (k >= 24) return nfx_execute(k, arg);
  if (k >= 14) return window_execute(k, op, n, arg);
  return execute(k, op, n, arg, shape, cs, nc);
}

/* ---- run-time input: the compact encoding of a data value (Noema.DataVal, format version 1) ----
 * The first line of standard input is the hex text of the encoding (NoemaShell.Rt.readInputV).
 * The decoder is iterative: a right-nested list is as deep as it is long. */

typedef struct { const uint8_t *p; uint64_t n; uint64_t pos; } Rd;
typedef struct { uint8_t *name; uint64_t k; uint64_t arity; } Sig;
typedef struct { uint64_t sig; uint64_t arity; uint64_t filled; V *fields; } Frame;

static void bad_input(void) { failp("input: malformed compact data encoding"); }

/* unsigned LEB128; a value beyond 64 bits is refused */
static uint64_t rd_var(Rd *r) {
  uint64_t v = 0;
  unsigned shift = 0;
  for (;;) {
    uint8_t b;
    if (r->pos >= r->n) bad_input();
    b = r->p[r->pos++];
    if (shift >= 64 || (shift == 63 && (b & 0x7E) != 0)) outcome_stuck("integer outside 64 bits (C backend)");
    v |= (uint64_t)(b & 0x7F) << shift;
    if (!(b & 0x80)) return v;
    shift += 7;
  }
}

/* unsigned LEB128 of up to 128 bits (the 128-bit literals of the compact encoding) */
static U128 rd_var128(Rd *r) {
  U128 v = 0;
  unsigned shift = 0;
  for (;;) {
    uint8_t b;
    if (r->pos >= r->n) bad_input();
    b = r->p[r->pos++];
    if (shift >= 128 || (shift == 126 && (b & 0x7C) != 0)) bad_input();
    v |= (U128)(b & 0x7F) << shift;
    if (!(b & 0x80)) return v;
    shift += 7;
  }
}

/* a literal node past the constructor tags of the table (`Noema.DataVal.dLitX`, WG-6416): the tag
 * is 14 + count + m, with m 0 i8, 1 i16, 2 u128, 3 i128, 4 char */
static V decode_lit_ext(Rd *r, uint64_t m) {
  switch (m) {
    case 0: { uint64_t n = rd_var(r); if (n > 0xFF) bad_input(); return mk_u(LK_I8, n); }
    case 1: { uint64_t n = rd_var(r); if (n > 0xFFFF) bad_input(); return mk_u(LK_I16, n); }
    case 2: { U128 n = rd_var128(r); return nrt_mk_wide(LK_U128, (uint64_t)n, (uint64_t)(n >> 64)); }
    case 3: { U128 n = rd_var128(r); return nrt_mk_wide(LK_I128, (uint64_t)n, (uint64_t)(n >> 64)); }
    case 4: {
      uint64_t n = rd_var(r);
      if (!(n < 0xD800 || (n > 0xDFFF && n < 0x110000))) bad_input();
      return mk_u(LK_CHAR, n);
    }
    default: bad_input();
  }
  return NULL;
}

/* a length-prefixed byte string: a pointer into the input */
static const uint8_t *rd_bytes(Rd *r, uint64_t *n) {
  uint64_t len = rd_var(r);
  const uint8_t *s;
  if (len > r->n - r->pos) bad_input();
  s = r->p + r->pos;
  r->pos += len;
  *n = len;
  return s;
}

static uint8_t *cstr_copy(const uint8_t *s, uint64_t n) {
  uint8_t *c = (uint8_t *)gc_alloc(n + 1);
  if (c == NULL) die("out of memory");
  if (n) memcpy(c, s, n);
  c[n] = 0;
  return c;
}

static uint64_t rd_fixed_le(Rd *r, unsigned k) {
  uint64_t v = 0;
  if (r->n - r->pos < k) bad_input();
  for (unsigned i = k; i > 0; i--) v = (v << 8) | r->p[r->pos + i - 1];
  r->pos += k;
  return v;
}

/* an unsigned LEB128 magnitude of any length */
static Bg rd_bigmag(Rd *r) {
  Bg acc = bg_zero();
  uint64_t shift = 0;
  for (;;) {
    uint8_t b;
    if (r->pos >= r->n) bad_input();
    b = r->p[r->pos++];
    if (b & 0x7Fu) acc = bg_add(acc, mag_shl(bg_u64(b & 0x7Fu, 0), shift));
    shift += 7;
    if (!(b & 0x80)) return acc;
    if (shift > ((uint64_t)1 << 24)) bad_input();
  }
}
/* a zigzag-coded int literal of the encoding: the 64-bit case first, then any size */
static V rd_int(Rd *r) {
  uint64_t start = r->pos, v = 0;
  unsigned sh = 0;
  int fits = 1;
  Bg m, q;
  for (;;) {
    uint8_t b;
    if (r->pos >= r->n) bad_input();
    b = r->p[r->pos++];
    if (sh > 56) { fits = 0; break; }
    v |= (uint64_t)(b & 0x7F) << sh;
    if (!(b & 0x80)) break;
    sh += 7;
  }
  if (fits) return (v & 1) ? nrt_mk_int(-(int64_t)(v >> 1) - 1) : nrt_mk_int((int64_t)(v >> 1));
  r->pos = start;
  m = rd_bigmag(r);
  if (m.n == 0 || !(m.d[0] & 1u)) {
    q = mag_shr1(m);
  } else {
    q = mag_shr1(bg_add(m, bg_u64(1, 0)));
    q.neg = 1;
  }
  bg_trim(&q);
  return bg_v(q);
}

/* a literal node, its tag already read (Noema.DataVal.pLit) */
static V decode_lit(Rd *r, uint64_t h) {
  switch (h) {
    case 0: return rd_int(r);
    case 1: return mk_bool(0);
    case 2: return mk_bool(1);
    case 3: {
      uint64_t n;
      const uint8_t *s = rd_bytes(r, &n);
      return nrt_mk_str(cstr_copy(s, n), n);
    }
    case 4: return nrt_mk_unit();
    case 5: return mk_u(LK_U64, rd_var(r));
    case 6: return mk_u(LK_U8, rd_var(r));
    case 7: return mk_u(LK_U16, rd_var(r));
    case 8: return mk_u(LK_U32, rd_var(r));
    case 9: return mk_u(LK_I32, rd_var(r));
    case 10: return mk_u(LK_I64, rd_var(r));
    case 11: return mk_u(LK_F32, rd_fixed_le(r, 4));
    case 12: return mk_u(LK_F64, rd_fixed_le(r, 8));
    case 13: {
      uint64_t n;
      const uint8_t *s = rd_bytes(r, &n);
      return nrt_mk_bytes(cstr_copy(s, n), n);
    }
    default: bad_input();
  }
  return NULL;
}

/* the value of a data value's encoding `p[0..n)`, all of it consumed */
static V decode_data(const uint8_t *p, uint64_t n) {
  Rd r = { p, n, 0 };
  uint64_t version, count, i;
  Sig *tb;
  Frame *st = NULL;
  uint64_t sp = 0, scap = 0;
  V val;
  version = rd_var(&r);
  if (version != 1) bad_input();
  count = rd_var(&r);
  if (count > n) bad_input();
  tb = (Sig *)calloc(count ? count : 1, sizeof(Sig));
  if (tb == NULL) die("out of memory");
  for (i = 0; i < count; i++) {
    uint64_t tn;
    const uint8_t *ts = rd_bytes(&r, &tn);
    tb[i].name = cstr_copy(ts, tn);
    tb[i].k = rd_var(&r);
    tb[i].arity = rd_var(&r);
  }
  for (;;) {
    uint64_t h = rd_var(&r);
    if (h < 14) {
      val = decode_lit(&r, h);
    } else {
      uint64_t j = h - 14;
      if (j >= count) {
        val = decode_lit_ext(&r, j - count);
      } else if (tb[j].arity == 0) {
        val = nrt_con(tb[j].k, tb[j].name, 0, NULL);
      } else {
        if (sp == scap) {
          scap = scap ? 2 * scap : 16;
          st = (Frame *)realloc(st, scap * sizeof(Frame));
          if (st == NULL) die("out of memory");
        }
        st[sp].sig = j;
        st[sp].arity = tb[j].arity;
        st[sp].filled = 0;
        st[sp].fields = (V *)calloc(tb[j].arity, sizeof(V));
        if (st[sp].fields == NULL) die("out of memory");
        sp++;
        continue;
      }
    }
    for (;;) {
      Frame *f;
      if (sp == 0) {
        if (r.pos != r.n) bad_input();
        return val;
      }
      f = &st[sp - 1];
      f->fields[f->filled++] = val;
      if (f->filled < f->arity) break;
      val = nrt_con(tb[f->sig].k, tb[f->sig].name, f->arity, f->fields);
      free(f->fields);
      sp--;
    }
  }
}

static V input_value;
static int input_read = 0;

/* the run-time input (Codegen.Backend.XExpr.inp): read once, from the first line of standard input */
V nrt_input(void) {
  uint64_t cap = 256, n = 0, bn = 0, i;
  int ch;
  uint8_t *hex, *bytes;
  if (input_read) return input_value;
  if (!gc_ready) gc_setup();
  gc_inhibit++;
  hex = (uint8_t *)malloc(cap);
  if (hex == NULL) die("out of memory");
  while ((ch = getchar()) != EOF && ch != '\n') {
    if (ch == '\r') continue;
    if (n == cap) { cap *= 2; hex = (uint8_t *)realloc(hex, cap); if (hex == NULL) die("out of memory"); }
    hex[n++] = (uint8_t)ch;
  }
  if (n % 2 != 0) failp("input: malformed hex");
  bytes = (uint8_t *)malloc(n / 2 + 1);
  if (bytes == NULL) die("out of memory");
  for (i = 0; i < n; i += 2) {
    int hi = -1, lo = -1;
    uint8_t a = hex[i], b = hex[i + 1];
    if (a >= '0' && a <= '9') hi = a - '0'; else if (a >= 'a' && a <= 'f') hi = a - 'a' + 10; else if (a >= 'A' && a <= 'F') hi = a - 'A' + 10;
    if (b >= '0' && b <= '9') lo = b - '0'; else if (b >= 'a' && b <= 'f') lo = b - 'a' + 10; else if (b >= 'A' && b <= 'F') lo = b - 'A' + 10;
    if (hi < 0 || lo < 0) failp("input: malformed hex");
    bytes[bn++] = (uint8_t)(hi * 16 + lo);
  }
  input_value = decode_data(bytes, bn);
  gc_inhibit--;
  nrt_root(&input_value);
  input_read = 1;
  return input_value;
}

/* ---- run-time input and the program ---- */

extern uint8_t *main_entry(void);

/* `--out FILE`: standard output goes to FILE.  Opening a file is the executor's, so it is one of its functions. */
NX_EXEC int nrt_redirect_stdout(const char *path) { return freopen(path, "wb", stdout) != NULL; }

#if !defined(NRT_LIBRARY) && !defined(NRT_BATCH)

/* Arguments: `--allow-read DIR` and `--allow-write DIR` (the only roots the native file kinds reach;
 * none given: the run has no file authority), `--fs-root DIR` (the root the file effects resolve against) and `--out FILE` (standard
 * output goes to FILE: a sandbox that captures only the first 16 MiB of what a program prints would
 * cut a large result off). */
/* Every Noema-built executable starts as a broker (WG-6429): `nbk_enter` (`noema_broker.c`, concatenated
 * after this file) re-launches the executable inside an AppContainer that holds only the switched
 * directories, and returns 1 with the worker's exit code; it returns 0 in the worker itself and when the
 * process is already inside an AppContainer.  A build that leaves the broker out does not link. */
extern int nbk_enter(int argc, char **argv, void (*prologue)(void), int *code);
static void nbk_prologue_main(void) { (void)main_entry(); }

int main(int argc, char **argv) {
  V v;
  nrt_stack_base = (uintptr_t)__builtin_frame_address(0);
  nrt_stack_init();
  {
    int code = 0;
    if (nbk_enter(argc, argv, nbk_prologue_main, &code)) return code;
  }
  {
    const char *sw = nrt_take_switches(&argc, argv);
    if (sw != NULL) { fprintf(stderr, "noema runtime: %s\n", sw); return 15; }
  }
  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "--fs-root") == 0 && i + 1 < argc) { fs_root = argv[++i]; continue; }
    if (strcmp(argv[i], "--out") == 0 && i + 1 < argc) {
      if (!nrt_redirect_stdout(argv[++i])) { fprintf(stderr, "noema runtime: cannot open the output file\n"); return 15; }
      continue;
    }
    fprintf(stderr, "noema runtime: unexpected argument %s\n", argv[i]);
    return 15;
  }
#ifdef _WIN32
  /* the outcome lines are LF-terminated, as on every other target: no CRLF translation */
  _setmode(_fileno(stdout), _O_BINARY);
  _setmode(_fileno(stdin), _O_BINARY);
#endif
  v = main_entry();
  fputs("\n{\"outcome\":\"value\",\"value\":", stdout);
  print_value(v);
  fputs("}\n", stdout);
  return 0;
}
#elif defined(NRT_LIBRARY)
/* Library mode (-DNRT_LIBRARY, WG-6308): the runtime is linked into a host program, which calls the
 * generated program's closures through the functions below instead of running `main`. */

/* the program's entry value (a function): installs the authority plan and evaluates the entry */
V nrt_lib_entry(void) {
  V v;
  if (!gc_ready) gc_setup();
  v = main_entry();
  return v;
}

/* the top of the calling thread's stack (the thread information block's StackBase): the collector
 * scans the stack of the thread that calls into the program, from the current frame up to it */
void nrt_lib_attach(void) {
#if defined(_WIN64)
  uintptr_t top;
  __asm__("movq %%gs:8, %0" : "=r"(top)); /* NT_TIB.StackBase */
  nrt_stack_base = top;
#else
  nrt_stack_base = (uintptr_t)__builtin_frame_address(0);
#endif
}

/* apply the closure `f` to `a` (Codegen.Backend.Lower: `app`) */
V nrt_lib_apply(V f, V a) { return nrt_res(nrt_apply1(f, a)); }

V nrt_lib_proj(V con, uint64_t i) { return ((V *)O(con)->p)[i]; }
uint64_t nrt_lib_tag(V con) { return O(con)->n1; }
uint64_t nrt_lib_nfields(V con) { return O(con)->n2; }
int64_t nrt_lib_int(V v) { return (int64_t)O(v)->n2; }
const uint8_t *nrt_lib_bytes(V v, uint64_t *n) { return bytesof(v, n); }
#endif
