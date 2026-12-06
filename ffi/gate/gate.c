/* Command gate engine: see gate.h.  Mirrors Noema.Gate.filter definition by definition. */
#include <stdlib.h>
#include <string.h>
#include "gate.h"

static int str_eq(gate_str a, gate_str b) {
  return a.n == b.n && (a.n == 0 || memcmp(a.p, b.p, a.n) == 0);
}

static int path_char(unsigned char c) {
  return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
         c == '_' || c == '.' || c == '-';
}

static unsigned char up(unsigned char c) { return (c >= 'a' && c <= 'z') ? (unsigned char)(c - 32) : c; }

/* reservedBases: CON PRN AUX NUL COM1-9 LPT1-9, on the part of the component before its first '.' */
static int reserved_base(const unsigned char *p, size_t n) {
  if (n == 3) {
    static const char *w[] = {"CON", "PRN", "AUX", "NUL"};
    for (int k = 0; k < 4; k++)
      if (up(p[0]) == (unsigned char)w[k][0] && up(p[1]) == (unsigned char)w[k][1] &&
          up(p[2]) == (unsigned char)w[k][2]) return 1;
  }
  if (n == 4 && p[3] >= '1' && p[3] <= '9') {
    if (up(p[0]) == 'C' && up(p[1]) == 'O' && up(p[2]) == 'M') return 1;
    if (up(p[0]) == 'L' && up(p[1]) == 'P' && up(p[2]) == 'T') return 1;
  }
  return 0;
}

static int comp_ok(const unsigned char *p, size_t n) {
  if (n == 0) return 0;
  if (n == 1 && p[0] == '.') return 0;
  if (n == 2 && p[0] == '.' && p[1] == '.') return 0;
  if (p[n - 1] == '.') return 0;
  size_t b = 0;
  while (b < n && p[b] != '.') b++;
  return !reserved_base(p, b);
}

int gate_path_ok(gate_str s) {
  if (s.n == 0 || s.n > 4096) return 0;
  for (size_t k = 0; k < s.n; k++)
    if (!path_char(s.p[k]) && s.p[k] != '/') return 0;
  size_t i = 0;
  for (;;) {
    size_t j = i;
    while (j < s.n && s.p[j] != '/') j++;
    if (!comp_ok(s.p + i, j - i)) return 0;
    if (j == s.n) return 1;
    i = j + 1;
  }
}

/* root is a component-wise prefix of p (both are valid paths) */
static int under(gate_str root, gate_str p) {
  if (p.n < root.n) return 0;
  if (root.n && memcmp(p.p, root.p, root.n) != 0) return 0;
  return p.n == root.n || p.p[root.n] == '/';
}

/* ---- native paths (Noema.Authority.parseNative, WG-6426) ----
 * A native absolute path is `D:` and a separator (D an ASCII letter, lower-cased) or two separators
 * (UNC), then components that are all valid; the first component of the result is the root marker "x:"
 * or "//".  A UNC path needs a server and a share.  Mirrors Noema/Authority/NativePath.lean; the
 * component rules are those of Noema.Authority.validComp (the same as the executor,
 * codegen/runtime/noema_rt.c `comp_valid`). */

static int nat_sep(unsigned char c) { return c == '/' || c == '\\'; }

static int is_device_name(const unsigned char *c, size_t n) {
  static const char *names[] = { "CON", "PRN", "AUX", "NUL",
    "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "COM\xC2\xB9", "COM\xC2\xB2", "COM\xC2\xB3",
    "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9", "LPT\xC2\xB9", "LPT\xC2\xB2", "LPT\xC2\xB3" };
  size_t b = 0;
  char base[16];
  while (b < n && c[b] != '.') b++;
  while (b > 0 && c[b - 1] == ' ') b--;
  if (b >= sizeof base) return 0;
  for (size_t i = 0; i < b; i++) base[i] = (char)up(c[i]);
  base[b] = 0;
  for (size_t k = 0; k < sizeof names / sizeof names[0]; k++)
    if (strlen(names[k]) == b && memcmp(names[k], base, b) == 0) return 1;
  return 0;
}

static int ncomp_valid(const unsigned char *c, size_t n) {
  if (n == 0) return 0;
  for (size_t i = 0; i < n; i++) {
    unsigned char ch = c[i];
    if (ch == ':' || ch < 32 || ch == 127 || ch == '*' || ch == '?' || ch == '"' || ch == '<' || ch == '>' || ch == '|') return 0;
  }
  if (c[n - 1] == '.' || c[n - 1] == ' ') return 0;
  return !is_device_name(c, n);
}

static const unsigned char nat_unc_mark[2] = { '/', '/' };
static const unsigned char nat_drive_marks[26][2] = {
  {'a',':'},{'b',':'},{'c',':'},{'d',':'},{'e',':'},{'f',':'},{'g',':'},{'h',':'},{'i',':'},
  {'j',':'},{'k',':'},{'l',':'},{'m',':'},{'n',':'},{'o',':'},{'p',':'},{'q',':'},{'r',':'},
  {'s',':'},{'t',':'},{'u',':'},{'v',':'},{'w',':'},{'x',':'},{'y',':'},{'z',':'} };

/* components in malloc storage (the caller frees); 0 when refused */
static int parse_native(gate_str s, gate_str **out, size_t *nout) {
  size_t cap = 8, k = 1, start, cstart;
  int unc = 0;
  gate_str *cs;
  if (s.n < 3) return 0;
  if (s.p[1] == ':') {
    unsigned char d = s.p[0];
    if (!((d >= 'a' && d <= 'z') || (d >= 'A' && d <= 'Z'))) return 0;
    if (!nat_sep(s.p[2])) return 0;
    start = 3;
  } else if (nat_sep(s.p[0]) && nat_sep(s.p[1])) {
    unc = 1;
    start = 2;
  } else return 0;
  cs = (gate_str *)malloc(cap * sizeof(gate_str));
  if (!cs) return 0;
  if (unc) { cs[0].p = nat_unc_mark; cs[0].n = 2; }
  else { unsigned char d = s.p[0]; cs[0].p = nat_drive_marks[(d >= 'a' ? d - 'a' : d - 'A')]; cs[0].n = 2; }
  cstart = start;
  for (size_t i = start; i <= s.n; i++) {
    if (i == s.n || nat_sep(s.p[i])) {
      if (!ncomp_valid(s.p + cstart, i - cstart)) { free(cs); return 0; }
      if (k == cap) {
        gate_str *g;
        cap *= 2;
        g = (gate_str *)realloc(cs, cap * sizeof(gate_str));
        if (!g) { free(cs); return 0; }
        cs = g;
      }
      cs[k].p = s.p + cstart;
      cs[k].n = i - cstart;
      k++;
      cstart = i + 1;
    }
  }
  if (unc && k < 3) { free(cs); return 0; }
  *out = cs;
  *nout = k;
  return 1;
}

/* `s` is a native path under one of the native roots (Noema.Gate.nativeUnder) */
static int native_under(const gate_constraint *k, gate_str s) {
  gate_str *cs;
  size_t nc;
  int ok = 0;
  if (!parse_native(s, &cs, &nc)) return 0;
  for (size_t j = 0; j < k->nstrs && !ok; j++) {
    gate_str *rc;
    size_t rn;
    if (!parse_native(k->strs[j], &rc, &rn)) continue;
    if (rn <= nc) {
      size_t i = 0;
      while (i < rn && str_eq(rc[i], cs[i])) i++;
      ok = (i == rn);
    }
    free(rc);
  }
  free(cs);
  return ok;
}

static int val_ok(int ty, const gate_val *v) {
  if (ty != v->ty) return 0;
  switch (ty) {
    case GATE_INT: return !v->big;
    case GATE_STR: return 1;
    default: return gate_path_ok(v->s);
  }
}

static int cons_ok(const gate_cmddecl *d, const gate_cmd *c, const gate_constraint *k) {
  size_t idx = 0;
  while (idx < d->nfields && !str_eq(d->fields[idx].name, k->field)) idx++;
  if (idx == d->nfields) return 0;
  if (idx >= c->nargs) return 0;
  const gate_val *v = &c->args[idx];
  switch (k->kind) {
    case GATE_INT_RANGE:
      return v->ty == GATE_INT && !v->big && k->lo <= v->i && v->i <= k->hi;
    case GATE_STR_IN:
      if (v->ty != GATE_STR) return 0;
      for (size_t j = 0; j < k->nstrs; j++) if (str_eq(k->strs[j], v->s)) return 1;
      return 0;
    case GATE_STR_MAXLEN:
      return v->ty == GATE_STR && (uint64_t)v->s.n <= k->maxlen;
    case GATE_PATH_UNDER:
      if (v->ty != GATE_PATH) return 0;
      for (size_t j = 0; j < k->nstrs; j++) if (under(k->strs[j], v->s)) return 1;
      return 0;
    case GATE_NATIVE_UNDER:
      if (v->ty != GATE_STR) return 0;
      return native_under(k, v->s);
    default: return 0;
  }
}

int gate_filter(const gate_policy *p, const gate_cmd *c) {
  const gate_cmddecl *d = 0;
  for (size_t i = 0; i < p->ncmds; i++)
    if (str_eq(p->cmds[i].name, c->name)) { d = &p->cmds[i]; break; }
  if (!d) return 1;
  if (d->nfields != c->nargs) return 2;
  for (size_t i = 0; i < d->nfields; i++)
    if (!val_ok(d->fields[i].ty, &c->args[i])) return 2;
  for (size_t g = 0; g < p->ngrants; g++) {
    const gate_grant *gr = &p->grants[g];
    if (!str_eq(gr->cmd, c->name)) continue;
    int ok = 1;
    for (size_t k = 0; k < gr->ncons && ok; k++) ok = cons_ok(d, c, &gr->cons[k]);
    if (ok) return 0;
  }
  return 3;
}
