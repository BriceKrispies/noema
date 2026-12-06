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
 *   NumCmp: eq 0, ne 1, lt 2, le 3, gt 4, ge 5;  IntWidth: u8 0, u16 1, u32 2, u64 3, i32 4, i64 5.
 * A failing primitive prints the `failed` outcome and exits with 10; a stuck run prints `stuck`
 * and exits with 11 (Noema.Backend.RunOutcome.exitCode).  The last line is the outcome.
 *
 * Not implemented (each prints `stuck` naming it): floating-point primitives, higher-order array
 * primitives (fold, map and their resumptions), effects.  See the capability record for WG-6274.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <inttypes.h>
#ifdef _WIN32
#include <io.h>
#include <fcntl.h>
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

static void json_bytes(const uint8_t *s, uint64_t n) {
  static const char hex[] = "0123456789abcdef";
  putchar('"');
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
  putchar('"');
}

static void outcome_failed(const uint8_t *m, uint64_t n) {
  fputs("{\"outcome\":\"failed\",\"message\":", stdout);
  json_bytes(m, n);
  fputs("}\n", stdout);
  exit(10);
}

static void outcome_stuck(const char *why) {
  fputs("{\"outcome\":\"stuck\",\"reason\":", stdout);
  json_bytes((const uint8_t *)why, strlen(why));
  fputs("}\n", stdout);
  exit(11);
}

static void failp(const char *m) { outcome_failed((const uint8_t *)m, strlen(m)); }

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

/* Effects are not implemented: the reference's host answers are not reproduced by this runtime. */
V nrt_perform(const uint8_t *op, uint64_t n, V arg) {
  (void)op; (void)n; (void)arg;
  outcome_stuck("effect not supported by the C backend");
  return NULL;
}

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

/* ---- fixed-width integers (Noema.Core.Num, IntWidth) ---- */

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
V nrt_p_iToInt(uint64_t wcode, V a) {
  int w = (int)wcode;
  return mk_int64((int64_t)w_toint(w, w_arg(w, a)));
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
V nrt_p_bytesGet(uint64_t kcode, V b, V off) {
  /* kcode: an integer width (0..5) only; the float codes are not implemented */
  uint64_t n;
  const uint8_t *p = bytesof(b, &n);
  int64_t o = getint(off);
  int w = (int)kcode;
  uint64_t k = (uint64_t)width_bits[w] / 8, r = 0;
  if (!(o >= 0 && (uint64_t)o + k <= n)) failp(bytes_oob);
  for (uint64_t i = k; i > 0; i--) r = (r << 8) | p[(uint64_t)o + i - 1];
  return w_lit(w, r);
}
V nrt_p_bytesSet(uint64_t kcode, V b, V off, V v) {
  uint64_t n;
  const uint8_t *p = bytesof(b, &n);
  int64_t o = getint(off);
  int w = (int)kcode;
  uint64_t k = (uint64_t)width_bits[w] / 8, x = w_arg(w, v);
  uint8_t *c;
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

/* ---- primitives: arrays (first order; fold and map are not implemented) ---- */

static V arr_new(uint64_t cap) {
  V r = obj(K_ARR);
  O(r)->n2 = cap;
  O(r)->p = (uint8_t *)calloc(cap ? cap : 1, sizeof(V));
  if (O(r)->p == NULL) die("out of memory");
  return r;
}
V nrt_p_arrEmpty(void) { return arr_new(0); }
V nrt_p_arrLen(V a) { if (O(a)->kind != K_ARR) outcome_stuck("primitive applied to a non-array"); return mk_int64((int64_t)O(a)->n1); }
V nrt_p_arrGet(V a, V i) {
  int64_t k = getint(i);
  if (O(a)->kind != K_ARR) outcome_stuck("primitive applied to a non-array");
  if (!(k >= 0 && (uint64_t)k < O(a)->n1)) outcome_stuck("array index out of range");
  return ((V *)O(a)->p)[k];
}
V nrt_p_arrPush(V a, V x) {
  uint64_t n = O(a)->n1;
  V r = arr_new(n + 1);
  if (n) memcpy(O(r)->p, O(a)->p, n * sizeof(V));
  ((V *)O(r)->p)[n] = x;
  O(r)->n1 = n + 1;
  return r;
}
V nrt_p_arrSet(V a, V i, V x) {
  int64_t k = getint(i);
  uint64_t n = O(a)->n1;
  V r;
  if (!(k >= 0 && (uint64_t)k < n)) outcome_stuck("array index out of range");
  r = arr_new(n);
  memcpy(O(r)->p, O(a)->p, n * sizeof(V));
  ((V *)O(r)->p)[k] = x;
  O(r)->n1 = n;
  return r;
}
V nrt_p_arrMake(V len, V v) {
  int64_t n = getint(len);
  V r;
  if (n < 0) outcome_stuck("array: negative length");
  r = arr_new((uint64_t)n);
  for (int64_t i = 0; i < n; i++) ((V *)O(r)->p)[i] = v;
  O(r)->n1 = (uint64_t)n;
  return r;
}

/* ---- the program ---- */

extern uint8_t *main_entry(void);

int main(void) {
  V v;
#ifdef _WIN32
  /* the outcome lines are LF-terminated, as on every other target: no CRLF translation */
  _setmode(_fileno(stdout), _O_BINARY);
#endif
  v = main_entry();
  fputs("{\"outcome\":\"value\",\"value\":", stdout);
  print_value(v);
  fputs("}\n", stdout);
  return 0;
}
