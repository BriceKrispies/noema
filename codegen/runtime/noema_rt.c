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
 * Every primitive of the kernel is implemented except `callForeign`; the network and tool effects
 * are refused by the backend (codegen adapter `NoemaTests.CBackend.refusedOps`).
 */
#define _CRT_RAND_S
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

typedef uint8_t *V;

enum { K_LIT = 1, K_STR = 2, K_BYTES = 3, K_CON = 4, K_CLO = 5, K_CELL = 6, K_ARR = 7 };
/* literal kinds (the codes of the generated `nrt_mk_bits`, and 1..3 for the rest) */
enum { LK_INT = 1, LK_BOOL = 2, LK_UNIT = 3, LK_U8 = 4, LK_U16 = 5, LK_U32 = 6, LK_U64 = 7,
       LK_I32 = 8, LK_I64 = 9, LK_F32 = 10, LK_F64 = 11 };

typedef struct Obj {
  uint64_t kind;
  uint64_t n1;  /* LIT: literal kind; STR/BYTES/ARR: length; CON: tag; CLO: function index */
  uint64_t n2;  /* LIT: bit pattern; CON: field count; ARR: capacity */
  uint8_t *p;   /* STR/BYTES: bytes; CON: fields (V array); CLO: code; CELL: head; ARR: items */
  uint8_t *q;   /* CON: type name (NUL-terminated); CLO: environment; CELL: tail */
} Obj;

#define O(v) ((Obj *)(v))

static void die(const char *m) { fprintf(stderr, "noema runtime: %s\n", m); exit(70); }

static V obj(uint64_t kind) {
  Obj *o = (Obj *)calloc(1, sizeof(Obj));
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
  exit(10);
}

static void outcome_stuck(const char *why) {
  fputs("\n{\"outcome\":\"stuck\",\"reason\":", stdout);
  json_bytes((const uint8_t *)why, strlen(why));
  fputs("}\n", stdout);
  exit(11);
}

static void failp(const char *m) { outcome_failed((const uint8_t *)m, strlen(m)); }

/* a denied request: `authority denied: <reason>` (RunOutcome.denied) */
static void outcome_denied(const uint8_t *op, uint64_t n, const uint8_t *reason, uint64_t rn) {
  fputs("\n{\"outcome\":\"denied\",\"op\":", stdout);
  json_bytes(op, n);
  fputs(",\"message\":\"authority denied: ", stdout);
  json_raw(reason, rn);
  fputs("\"}\n", stdout);
  exit(12);
}

static void outcome_hosterr(const uint8_t *op, uint64_t n, const char *msg) {
  fputs("\n{\"outcome\":\"host-error\",\"op\":", stdout);
  json_bytes(op, n);
  fputs(",\"message\":", stdout);
  json_bytes((const uint8_t *)msg, strlen(msg));
  fputs("}\n", stdout);
  exit(13);
}

/* ---- printing values (the wire format of Noema.Api.encLit and Noema.Backend.encIRValue) ---- */

static void print_value(V v);

static void print_list_env(V cells) {
  int first = 1;
  putchar('[');
  for (V c = cells; c != NULL; c = O(c)->q) {
    if (!first) putchar(',');
    first = 0;
    print_value(O(c)->p);
  }
  putchar(']');
}

static void print_value(V v) {
  Obj *o = O(v);
  switch (o->kind) {
    case K_LIT:
      switch (o->n1) {
        case LK_INT: printf("{\"int\":%" PRId64 "}", (int64_t)o->n2); break;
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
        default: die("print: literal kind");
      }
      break;
    case K_STR:
      fputs("{\"str\":", stdout); json_bytes(o->p, o->n1); fputs("}", stdout);
      break;
    case K_BYTES: {
      static const char hex[] = "0123456789abcdef";
      fputs("{\"bytes\":\"", stdout);
      for (uint64_t i = 0; i < o->n1; i++) { putchar(hex[o->p[i] / 16]); putchar(hex[o->p[i] % 16]); }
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
      printf("{\"clo\":%" PRIu64 ",\"env\":", o->n1);
      print_list_env((V)o->q);
      fputs("}", stdout);
      break;
    case K_ARR: {
      V *xs = (V *)o->p;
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

V nrt_mk_int(int64_t v) { V r = obj(K_LIT); O(r)->n1 = LK_INT; O(r)->n2 = (uint64_t)v; return r; }
V nrt_mk_bool(uint8_t b) { V r = obj(K_LIT); O(r)->n1 = LK_BOOL; O(r)->n2 = b ? 1 : 0; return r; }
V nrt_mk_unit(void) { V r = obj(K_LIT); O(r)->n1 = LK_UNIT; return r; }
V nrt_mk_bits(uint64_t kind, uint64_t bits) { V r = obj(K_LIT); O(r)->n1 = kind; O(r)->n2 = bits; return r; }
V nrt_mk_str(const uint8_t *b, uint64_t n) { V r = obj(K_STR); O(r)->n1 = n; O(r)->p = (uint8_t *)b; return r; }
V nrt_mk_bytes(const uint8_t *b, uint64_t n) { V r = obj(K_BYTES); O(r)->n1 = n; O(r)->p = (uint8_t *)b; return r; }

/* ---- environments, closures, constructors ---- */

V nrt_env_nil(void) { return NULL; }
V nrt_cons(V h, V t) { V r = obj(K_CELL); O(r)->p = h; O(r)->q = t; return r; }
V nrt_env_fun(V arg, V self) { return nrt_cons(arg, nrt_cons(self, O(self)->q)); }

V nrt_nth(V env, uint64_t i) {
  for (V c = env; c != NULL; c = O(c)->q) {
    if (i == 0) return O(c)->p;
    i--;
  }
  outcome_stuck("unbound variable");
  return NULL;
}

V nrt_clo(uint64_t idx, uint8_t *code, V env) {
  V r = obj(K_CLO); O(r)->n1 = idx; O(r)->p = code; O(r)->q = env; return r;
}

uint8_t *nrt_clo_fn(V c) {
  if (O(c)->kind != K_CLO) outcome_stuck("application of a non-function");
  return O(c)->p;
}

V nrt_con(uint64_t tag, const uint8_t *tyname, uint64_t n, V *fields) {
  V r = obj(K_CON);
  V *copy = (V *)calloc(n == 0 ? 1 : n, sizeof(V));
  if (copy == NULL) die("out of memory");
  for (uint64_t i = 0; i < n; i++) copy[i] = fields[i];
  O(r)->n1 = tag; O(r)->n2 = n; O(r)->p = (uint8_t *)copy; O(r)->q = (uint8_t *)tyname;
  return r;
}

uint64_t nrt_tag(V v) {
  if (O(v)->kind != K_CON) outcome_stuck("case on a non-constructor");
  return O(v)->n1;
}

/* the IR's `vs.reverse ++ env`: the last field is variable 0 */
V nrt_bind(V v, V env) {
  V r = env;
  if (O(v)->kind != K_CON) outcome_stuck("case on a non-constructor");
  for (uint64_t i = 0; i < O(v)->n2; i++) r = nrt_cons(((V *)O(v)->p)[i], r);
  return r;
}

uint8_t nrt_truth(V v) {
  if (O(v)->kind != K_LIT || O(v)->n1 != LK_BOOL) outcome_stuck("condition is not a boolean");
  return (uint8_t)O(v)->n2;
}

void nrt_stuck_code(uint64_t code) {
  if (code == 1) outcome_stuck("missing case alternative");
  outcome_stuck("runtime error");
}

V nrt_fail(const uint8_t *m, uint64_t n) { outcome_failed(m, n); return NULL; }

/* ---- primitives: helpers ---- */

static int64_t getint(V v) {
  if (O(v)->kind != K_LIT || O(v)->n1 != LK_INT) outcome_stuck("primitive applied to a non-literal");
  return (int64_t)O(v)->n2;
}
static uint64_t getbits(V v) {
  if (O(v)->kind != K_LIT) outcome_stuck("primitive applied to a non-literal");
  return O(v)->n2;
}
static int getbool(V v) {
  if (O(v)->kind != K_LIT || O(v)->n1 != LK_BOOL) outcome_stuck("primitive applied to a non-literal");
  return (int)O(v)->n2;
}
static V mk_int64(int64_t x) { return nrt_mk_int(x); }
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
  return O(v)->p;
}
static V mk_str_copy(const uint8_t *b, uint64_t n) {
  uint8_t *c = (uint8_t *)malloc(n + 1);
  if (c == NULL) die("out of memory");
  if (n) memcpy(c, b, n);
  c[n] = 0;
  return nrt_mk_str(c, n);
}

/* signed int64 arithmetic that refuses to wrap (the Noema `int` is unbounded) */
static int64_t chk_add(int64_t a, int64_t b) { int64_t r; if (__builtin_add_overflow(a, b, &r)) outcome_stuck("integer outside 64 bits (C backend)"); return r; }
static int64_t chk_sub(int64_t a, int64_t b) { int64_t r; if (__builtin_sub_overflow(a, b, &r)) outcome_stuck("integer outside 64 bits (C backend)"); return r; }
static int64_t chk_mul(int64_t a, int64_t b) { int64_t r; if (__builtin_mul_overflow(a, b, &r)) outcome_stuck("integer outside 64 bits (C backend)"); return r; }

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

V nrt_p_intAdd(V a, V b) { return mk_int64(chk_add(getint(a), getint(b))); }
V nrt_p_intSub(V a, V b) { return mk_int64(chk_sub(getint(a), getint(b))); }
V nrt_p_intMul(V a, V b) { return mk_int64(chk_mul(getint(a), getint(b))); }
V nrt_p_intDiv(V a, V b) {
  int64_t x = getint(a), y = getint(b);
  if (y == 0) failp("division by zero");
  if (x == INT64_MIN && y == -1) outcome_stuck("integer outside 64 bits (C backend)");
  return mk_int64(e_div(x, y));
}
V nrt_p_intMod(V a, V b) {
  int64_t x = getint(a), y = getint(b);
  if (y == 0) failp("division by zero");
  if (y == -1) return mk_int64(0);
  return mk_int64(e_mod(x, y));
}
V nrt_p_intNeg(V a) { return mk_int64(chk_sub(0, getint(a))); }
V nrt_p_intLt(V a, V b) { return mk_bool(getint(a) < getint(b)); }
V nrt_p_intLe(V a, V b) { return mk_bool(getint(a) <= getint(b)); }
V nrt_p_intEq(V a, V b) { return mk_bool(getint(a) == getint(b)); }

V nrt_p_boolNot(V a) { return mk_bool(!getbool(a)); }
V nrt_p_boolAnd(V a, V b) { return mk_bool(getbool(a) && getbool(b)); }
V nrt_p_boolOr(V a, V b) { return mk_bool(getbool(a) || getbool(b)); }
V nrt_p_boolEq(V a, V b) { return mk_bool((getbool(a) != 0) == (getbool(b) != 0)); }

V nrt_p_strAppend(V a, V b) {
  uint64_t na, nb;
  const uint8_t *sa = strbytes(a, &na), *sb = strbytes(b, &nb);
  uint8_t *c = (uint8_t *)malloc(na + nb + 1);
  if (c == NULL) die("out of memory");
  if (na) memcpy(c, sa, na);
  if (nb) memcpy(c + na, sb, nb);
  c[na + nb] = 0;
  return nrt_mk_str(c, na + nb);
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
  char buf[32];
  int k = snprintf(buf, sizeof buf, "%" PRId64, getint(a));
  return mk_str_copy((const uint8_t *)buf, (uint64_t)k);
}
V nrt_p_strByteAt(V s, V i) {
  uint64_t n;
  const uint8_t *b = strbytes(s, &n);
  int64_t k = getint(i);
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
  int64_t o = getint(off), l = getint(len);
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
  int64_t x = getint(a);
  if (x < 0) failp("u64 out of range");
  return mk_u(LK_U64, (uint64_t)x);
}
V nrt_p_u64ToInt(V a) { return mk_int64((int64_t)getbits(a)); }

/* ---- primitives: fixed-width integers (codes in the header comment) ---- */

static const int width_bits[6] = { 8, 16, 32, 64, 32, 64 };
static const int width_signed[6] = { 0, 0, 0, 0, 1, 1 };
static const char *width_name[6] = { "u8", "u16", "u32", "u64", "i32", "i64" };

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
  static const uint64_t kinds[6] = { LK_U8, LK_U16, LK_U32, LK_U64, LK_I32, LK_I64 };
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
    default: outcome_stuck("fixed-width primitive applied to a non-integer");
  }
  return 0;
}

static uint64_t w_arg(int w, V v) {
  if (O(v)->kind != K_LIT) outcome_stuck("primitive applied to a non-literal");
  if (width_of_lit(v) != w) outcome_stuck("fixed-width primitive: width mismatch");
  return O(v)->n2;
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
  return w_binop(w, op, w_arg(w, a), w_arg(w, b));
}
V nrt_p_iUn(uint64_t op, uint64_t wcode, V a) {
  int w = (int)wcode;
  uint64_t x = w_arg(w, a);
  if (op == 0) return w_lit(w, w_wrap(w, -w_toint(w, x) - 1));
  return w_lit(w, w_wrap(w, -w_toint(w, x)));
}
V nrt_p_iCmp(uint64_t c, uint64_t wcode, V a, V b) {
  int w = (int)wcode;
  __int128 x = w_toint(w, w_arg(w, a)), y = w_toint(w, w_arg(w, b));
  int r = 0;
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
  return w_lit(d, w_wrap(d, w_toint(s, w_arg(s, a))));
}
V nrt_p_iOfInt(uint64_t wcode, V a) {
  int w = (int)wcode;
  __int128 x = getint(a);
  char msg[64];
  if (x < w_min(w) || x > w_max(w)) { snprintf(msg, sizeof msg, "%s out of range", width_name[w]); failp(msg); }
  return w_lit(w, w_wrap(w, x));
}
/* the kernel's int is unbounded; the C backend's is 64-bit and refuses a value outside it */
V nrt_p_iToInt(uint64_t wcode, V a) {
  int w = (int)wcode;
  __int128 x = w_toint(w, w_arg(w, a));
  if (x < (__int128)INT64_MIN || x > (__int128)INT64_MAX) outcome_stuck("integer outside 64 bits (C backend)");
  return mk_int64((int64_t)x);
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

/* integer to float: correctly rounded (the kernel's int is 64-bit here) */
V nrt_p_fOfInt(uint64_t wcode, V a) {
  int w = (int)wcode;
  int64_t i = getint(a);
  if (w == 0) return mk_float(0, f32bits((float)i));
  return mk_float(1, f64bits((double)i));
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
  if (!(t >= -9223372036854775808.0 && t < 9223372036854775808.0)) outcome_stuck("integer outside 64 bits (C backend)");
  return mk_int64((int64_t)t);
}

/* truncation saturating at the destination's bounds; a NaN gives 0 (the kernel's `toIntSat`) */
V nrt_p_fToIntSat(uint64_t wcode, uint64_t dcode, V a) {
  int w = (int)wcode, d = (int)dcode;
  uint64_t x = fbits_arg(w, a);
  double t;
  double hi_excl, lo_val;
  if (fnan(w, x)) return w_lit(d, 0);
  t = trunc(w == 0 ? (double)f32of(x) : f64of(x));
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
  int64_t n = getint(len);
  uint64_t f = getbits(fill);
  if (n < 0) failp("bytes: negative length");
  uint8_t *c = (uint8_t *)malloc((size_t)n + 1);
  if (c == NULL) die("out of memory");
  memset(c, (int)f, (size_t)n);
  return nrt_mk_bytes(c, (uint64_t)n);
}
V nrt_p_bytesLen(V b) { uint64_t n; bytesof(b, &n); return mk_int64((int64_t)n); }
/* kcode: an integer width (0..5), or a float (6 binary32, 7 binary64) */
V nrt_p_bytesGet(uint64_t kcode, V b, V off) {
  uint64_t n;
  const uint8_t *p = bytesof(b, &n);
  int64_t o = getint(off);
  int w = (int)kcode;
  uint64_t k, r = 0;
  if (w >= 6) {
    k = w == 6 ? 4 : 8;
  } else {
    k = (uint64_t)width_bits[w] / 8;
  }
  if (!(o >= 0 && (uint64_t)o + k <= n)) failp(bytes_oob);
  for (uint64_t i = k; i > 0; i--) r = (r << 8) | p[(uint64_t)o + i - 1];
  if (w == 6) return mk_float(0, r);
  if (w == 7) return mk_float(1, r);
  return w_lit(w, r);
}
V nrt_p_bytesSet(uint64_t kcode, V b, V off, V v) {
  uint64_t n;
  const uint8_t *p = bytesof(b, &n);
  int64_t o = getint(off);
  int w = (int)kcode;
  uint64_t k, x;
  uint8_t *c;
  if (w >= 6) {
    k = w == 6 ? 4 : 8;
    x = fbits_arg(w == 6 ? 0 : 1, v);
  } else {
    k = (uint64_t)width_bits[w] / 8;
    x = w_arg(w, v);
  }
  if (!(o >= 0 && (uint64_t)o + k <= n)) failp(bytes_oob);
  c = (uint8_t *)malloc(n + 1);
  if (c == NULL) die("out of memory");
  memcpy(c, p, n);
  for (uint64_t i = 0; i < k; i++) c[(uint64_t)o + i] = (uint8_t)(x >> (8 * i));
  c[n] = 0;
  return nrt_mk_bytes(c, n);
}
V nrt_p_bytesSlice(V b, V off, V len) {
  uint64_t n;
  const uint8_t *p = bytesof(b, &n);
  int64_t o = getint(off), l = getint(len);
  uint8_t *c;
  if (!(o >= 0 && l >= 0 && (uint64_t)o + (uint64_t)l <= n)) failp(bytes_oob);
  c = (uint8_t *)malloc((size_t)l + 1);
  if (c == NULL) die("out of memory");
  if (l) memcpy(c, p + o, (size_t)l);
  c[l] = 0;
  return nrt_mk_bytes(c, (uint64_t)l);
}
V nrt_p_bytesConcat(V a, V b) {
  uint64_t na, nb;
  const uint8_t *pa = bytesof(a, &na), *pb = bytesof(b, &nb);
  uint8_t *c = (uint8_t *)malloc(na + nb + 1);
  if (c == NULL) die("out of memory");
  if (na) memcpy(c, pa, na);
  if (nb) memcpy(c + na, pb, nb);
  c[na + nb] = 0;
  return nrt_mk_bytes(c, na + nb);
}

/* ---- primitives: arrays (Noema.Core.Arr: failures as the kernel's arrOob / arrNegLen) ---- */

static const char *arr_oob = "array: out of bounds";
static const char *arr_neg = "array: negative length";

static V arr_new(uint64_t cap) {
  V r = obj(K_ARR);
  O(r)->n2 = cap;
  O(r)->p = (uint8_t *)calloc(cap ? cap : 1, sizeof(V));
  if (O(r)->p == NULL) die("out of memory");
  return r;
}
static V *arr_items(V a) {
  if (O(a)->kind != K_ARR) outcome_stuck("primitive applied to a non-array");
  return (V *)O(a)->p;
}
static uint64_t arr_len(V a) {
  if (O(a)->kind != K_ARR) outcome_stuck("primitive applied to a non-array");
  return O(a)->n1;
}

/* a function value applied to one argument: the generated code's convention f(arg, self) */
static V apply1(V f, V x) {
  if (O(f)->kind != K_CLO) outcome_stuck("application of a non-function");
  return ((V (*)(V, V))(void *)O(f)->p)(x, f);
}
static V apply2(V f, V a, V b) { return apply1(apply1(f, a), b); }

V nrt_p_arrEmpty(void) { return arr_new(0); }
V nrt_p_arrLen(V a) { return mk_int64((int64_t)arr_len(a)); }
V nrt_p_arrGet(V a, V i) {
  int64_t k = getint(i);
  uint64_t n = arr_len(a);
  if (!(k >= 0 && (uint64_t)k < n)) failp(arr_oob);
  return arr_items(a)[k];
}
V nrt_p_arrPush(V a, V x) {
  uint64_t n = arr_len(a);
  V r = arr_new(n + 1);
  if (n) memcpy(O(r)->p, O(a)->p, n * sizeof(V));
  ((V *)O(r)->p)[n] = x;
  O(r)->n1 = n + 1;
  return r;
}
V nrt_p_arrSet(V a, V i, V x) {
  int64_t k = getint(i);
  uint64_t n = arr_len(a);
  V r;
  if (!(k >= 0 && (uint64_t)k < n)) failp(arr_oob);
  r = arr_new(n);
  memcpy(O(r)->p, O(a)->p, n * sizeof(V));
  ((V *)O(r)->p)[k] = x;
  O(r)->n1 = n;
  return r;
}
V nrt_p_arrMake(V len, V v) {
  int64_t n = getint(len);
  V r;
  if (n < 0) failp(arr_neg);
  r = arr_new((uint64_t)n);
  for (int64_t i = 0; i < n; i++) ((V *)O(r)->p)[i] = v;
  O(r)->n1 = (uint64_t)n;
  return r;
}
V nrt_p_arrSlice(V a, V off, V len) {
  uint64_t n = arr_len(a);
  int64_t o = getint(off), l = getint(len);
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
  int64_t k = getint(i);
  uint64_t n = arr_len(a);
  if (k < 0) failp(arr_oob);
  for (uint64_t j = (uint64_t)k; j < n; j++) acc = apply2(f, acc, arr_items(a)[j]);
  return acc;
}
V nrt_p_arrMapK(V a, V f, V i, V out, V y) {
  int64_t k = getint(i);
  uint64_t n = arr_len(a), m = arr_len(out);
  V r;
  if (k < 0) failp(arr_oob);
  r = arr_new(m + 1 + (k < (int64_t)n ? n - (uint64_t)k : 0));
  if (m) memcpy(O(r)->p, O(out)->p, m * sizeof(V));
  ((V *)O(r)->p)[m] = y;
  uint64_t c = m + 1;
  for (uint64_t j = (uint64_t)k; j < n; j++) ((V *)O(r)->p)[c++] = apply1(f, arr_items(a)[j]);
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

void nrt_auth_cap(uint64_t kind, uint64_t tag) {
  if (ncaps == capcap) {
    capcap = capcap ? 2 * capcap : 8;
    caps = (Cap *)realloc(caps, capcap * sizeof(Cap));
    if (caps == NULL) die("out of memory");
  }
  caps[ncaps].kind = kind;
  caps[ncaps].tag = tag;
  caps[ncaps].ncomp = 0;
  caps[ncaps].comp = NULL;
  ncaps++;
}

void nrt_auth_comp(const uint8_t *p, uint64_t n) {
  Cap *c;
  if (ncaps == 0) die("authority: component without a capability");
  c = &caps[ncaps - 1];
  c->comp = (Str *)realloc(c->comp, (c->ncomp + 1) * sizeof(Str));
  if (c->comp == NULL) die("out of memory");
  c->comp[c->ncomp].p = p;
  c->comp[c->ncomp].n = n;
  c->ncomp++;
}

/* Noema.Authority.Host: the kinds, in `Kind.all` order, and their operation names */
static const char *kind_ops[10] = {
  "host.console.write", "host.console.read", "host.clock.now", "host.random.u64",
  "host.fs.read", "host.fs.write", "host.fs.create", "host.fs.delete", "host.fs.list", "host.fs.meta" };

static int kind_of_op(const uint8_t *op, uint64_t n) {
  for (int k = 0; k < 10; k++)
    if (strlen(kind_ops[k]) == n && memcmp(kind_ops[k], op, n) == 0) return k;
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

/* the operation's argument shape (Noema.Authority.rawSubject): 1 unit, 2 path (with its string) */
static int raw_subject(int k, V arg, const uint8_t **p, uint64_t *pn) {
  Obj *o = O(arg);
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
static V fs_list_dir(const uint8_t *op, uint64_t opn, const char *dir) {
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

/* `perform op v` (Noema.Backend.hostPlan): authority first, then the action; denials and host errors
 * end the run with their structured outcome. */
V nrt_perform(const uint8_t *op, uint64_t n, V arg) {
  int k;
  int shape;
  const uint8_t *p = NULL;
  uint64_t pn = 0;
  Str *cs = NULL;
  uint64_t nc = 0;
  Str bad;
  int allowed = 0;
  if (!(n >= 5 && memcmp(op, "host.", 5) == 0)) deny(op, n, "not a host operation");
  k = kind_of_op(op, n);
  if (k < 0) deny(op, n, "unknown host operation");
  shape = raw_subject(k, arg, &p, &pn);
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
  for (uint64_t c = 0; c < ncaps && !allowed; c++) {
    Cap *cap = &caps[c];
    if (cap->kind != (uint64_t)k) continue;
    if (cap->tag == 0) allowed = 1;
    else if (cap->tag == 1 && shape == 1) allowed = 1;
    else if (cap->tag == 2 && shape == 2 && within(cap->comp, cap->ncomp, cs, nc)) allowed = 1;
  }
  if (!allowed) deny(op, n, "not authorized by requested, permitted and granted authority");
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
  uint8_t *c = (uint8_t *)malloc(n + 1);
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

/* a literal node, its tag already read (Noema.DataVal.pLit) */
static V decode_lit(Rd *r, uint64_t h) {
  switch (h) {
    case 0: {
      /* zigzag: even m is m/2, odd m is -(m/2) - 1; outside the int64 range is refused */
      uint64_t m = rd_var(r), q = m >> 1;
      if (!(m & 1)) {
        if (q > (uint64_t)INT64_MAX) outcome_stuck("integer outside 64 bits (C backend)");
        return mk_int64((int64_t)q);
      }
      if (q > (uint64_t)INT64_MAX) outcome_stuck("integer outside 64 bits (C backend)");
      return mk_int64(-(int64_t)q - 1);
    }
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
      if (j >= count) bad_input();
      if (tb[j].arity == 0) {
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
  input_read = 1;
  return input_value;
}

/* ---- run-time input and the program ---- */

extern uint8_t *main_entry(void);

int main(int argc, char **argv) {
  V v;
#ifdef _WIN32
  /* the outcome lines are LF-terminated, as on every other target: no CRLF translation */
  _setmode(_fileno(stdout), _O_BINARY);
  _setmode(_fileno(stdin), _O_BINARY);
#endif
  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "--fs-root") == 0 && i + 1 < argc) { fs_root = argv[++i]; continue; }
    fprintf(stderr, "noema runtime: unexpected argument %s\n", argv[i]);
    return 15;
  }
  v = main_entry();
  fputs("\n{\"outcome\":\"value\",\"value\":", stdout);
  print_value(v);
  fputs("}\n", stdout);
  return 0;
}
