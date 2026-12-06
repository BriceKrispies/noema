/* Threaded fixed-tree reduction (WG-6306).
 *
 * `reduce` combines the elements xs[lo .. lo+n) as the balanced tree fixed by the language
 * (Noema.Parallel.treeRange):  z for no element, the element for one, and otherwise
 *     op(reduce(first n/2), reduce(the other n - n/2)).
 * The tree depends on n alone.  Threads only decide where the two halves are evaluated: a node at
 * depth < D evaluates its right half on another thread, the nodes below run in place.  Every D gives
 * the same tree, so the number of threads cannot change a single bit (Noema.Parallel.parReduce_eq).
 *
 * Bit patterns travel in a uint64 (binary32 in the low 32 bits).  `farith` is the kernel's float
 * arithmetic exactly as noema_rt.c has it: an operation with a NaN operand returns the first NaN
 * operand, quieted; an invalid operation without one returns the default NaN; min and max are
 * `a < b ? a : b` and `a > b ? a : b`.  Build with -ffp-contract=off (no fused operations).
 *
 * Standalone harness (-DNOEMA_PAR_MAIN): reads cases from stdin, one per line
 *     id op width z n e0 .. e(n-1)          (op: add sub mul div min max; width: 32 or 64; hex bits)
 * and prints `id r1 r2 r3 r4`: the result at 1, 2, 3 and 8 threads (in hex, width/4 digits). */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <pthread.h>
#endif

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

/* op: 0 add, 1 sub, 2 mul, 3 div, 4 min, 5 max;  w: 0 binary32, 1 binary64 */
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

typedef struct {
  const uint64_t *xs;
  uint64_t z;
  int op, w;
} par_ctx;

typedef struct {
  const par_ctx *c;
  size_t lo, n;
  int depth;
  uint64_t out;
} par_job;

static uint64_t par_red(const par_ctx *c, size_t lo, size_t n, int depth);

#ifdef _WIN32
static DWORD WINAPI par_entry(LPVOID p) {
  par_job *j = (par_job *)p;
  j->out = par_red(j->c, j->lo, j->n, j->depth);
  return 0;
}
#else
static void *par_entry(void *p) {
  par_job *j = (par_job *)p;
  j->out = par_red(j->c, j->lo, j->n, j->depth);
  return 0;
}
#endif

static uint64_t par_red(const par_ctx *c, size_t lo, size_t n, int depth) {
  if (n == 0) return c->z;
  if (n == 1) return c->xs[lo];
  size_t h = n / 2;
  uint64_t l, r;
  if (depth > 0) {
    par_job j = { c, lo + h, n - h, depth - 1, 0 };
    int spawned = 0;
#ifdef _WIN32
    HANDLE t = CreateThread(0, 0, par_entry, &j, 0, 0);
    spawned = t != 0;
#else
    pthread_t t;
    spawned = pthread_create(&t, 0, par_entry, &j) == 0;
#endif
    l = par_red(c, lo, h, depth - 1);
    if (spawned) {
#ifdef _WIN32
      WaitForSingleObject(t, INFINITE);
      CloseHandle(t);
#else
      pthread_join(t, 0);
#endif
      r = j.out;
    } else {
      r = par_red(c, lo + h, n - h, depth - 1); /* no thread available: same tree, in place */
    }
  } else {
    l = par_red(c, lo, h, 0);
    r = par_red(c, lo + h, n - h, 0);
  }
  return farith(c->op, c->w, l, r);
}

/* The reduction of xs[0 .. n) on up to `threads` threads (the cut depth is ceil(log2 threads)). */
uint64_t noema_par_reduce(int op, int w, uint64_t z, const uint64_t *xs, size_t n, unsigned threads) {
  int depth = 0;
  while (((size_t)1 << depth) < threads) depth++;
  par_ctx c = { xs, z, op, w };
  return par_red(&c, 0, n, depth);
}

#ifdef NOEMA_PAR_MAIN
static void put(int w, uint64_t v) { printf(w == 0 ? " %08llx" : " %016llx", (unsigned long long)v); }

int main(void) {
  static const unsigned threads[4] = { 1, 2, 3, 8 };
  static const char *ops[6] = { "add", "sub", "mul", "div", "min", "max" };
  unsigned long long id, z, nn;
  char opn[8];
  int width;
  while (scanf("%llu %7s %d %llx %llu", &id, opn, &width, &z, &nn) == 5) {
    size_t n = (size_t)nn;
    int op = -1, w = width == 32 ? 0 : 1;
    for (int i = 0; i < 6; i++) if (strcmp(opn, ops[i]) == 0) op = i;
    uint64_t *xs = (uint64_t *)malloc((n ? n : 1) * sizeof *xs);
    if (op < 0 || !xs) { fprintf(stderr, "bad case %llu\n", id); return 2; }
    for (size_t i = 0; i < n; i++) {
      unsigned long long x;
      if (scanf("%llx", &x) != 1) { fprintf(stderr, "short case %llu\n", id); return 2; }
      xs[i] = x;
    }
    printf("%llu", id);
    for (int t = 0; t < 4; t++) put(w, noema_par_reduce(op, w, z, xs, n, threads[t]));
    printf("\n");
    free(xs);
  }
  return 0;
}
#endif
