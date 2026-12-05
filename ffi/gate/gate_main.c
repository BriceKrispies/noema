/* Differential-test driver: decodes commands from a corpus file, prints one decision digit per line.
 * Build: gcc -O2 -I<dir of generated header> gate.c gate_main.c -o gate_main
 * The generated header (Noema.Gate.CGen.policyHeader) defines `GATE_POLICY`.
 * Corpus line: <name> <nargs> <arg>...  with name = hex bytes or "_" (empty); arg = "i<decimal>",
 * "s<hex|_>" or "p<hex|_>". */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "gate.h"
#include "gate_policy.h"

#define MAXLINE (1 << 20)
#define MAXARGS 64

static int hexv(int c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  return -1;
}

static int decode_hex(const char *t, gate_str *out) {
  if (t[0] == '_' && t[1] == 0) { out->p = (const unsigned char *)""; out->n = 0; return 1; }
  size_t n = strlen(t);
  if (n % 2) return 0;
  unsigned char *b = (unsigned char *)malloc(n / 2 + 1);
  for (size_t i = 0; i < n / 2; i++) {
    int h = hexv(t[2 * i]), l = hexv(t[2 * i + 1]);
    if (h < 0 || l < 0) return 0;
    b[i] = (unsigned char)(h * 16 + l);
  }
  out->p = b; out->n = n / 2;
  return 1;
}

int main(int argc, char **argv) {
  if (argc < 2) return 2;
  FILE *f = fopen(argv[1], "r");
  if (!f) return 2;
  char *line = (char *)malloc(MAXLINE);
  gate_val args[MAXARGS];
  while (fgets(line, MAXLINE, f)) {
    size_t L = strlen(line);
    while (L && (line[L - 1] == '\n' || line[L - 1] == '\r')) line[--L] = 0;
    char *tok = strtok(line, " ");
    gate_cmd c;
    if (!tok || !decode_hex(tok, &c.name)) return 3;
    tok = strtok(0, " ");
    size_t n = tok ? (size_t)atoi(tok) : 0;
    if (n > MAXARGS) return 3;
    for (size_t i = 0; i < n; i++) {
      tok = strtok(0, " ");
      if (!tok) return 3;
      gate_val *v = &args[i];
      memset(v, 0, sizeof *v);
      if (tok[0] == 'i') {
        v->ty = GATE_INT;
        errno = 0;
        v->i = strtoll(tok + 1, 0, 10);
        if (errno == ERANGE) v->big = 1;
      } else if (tok[0] == 's' || tok[0] == 'p') {
        v->ty = tok[0] == 's' ? GATE_STR : GATE_PATH;
        if (!decode_hex(tok + 1, &v->s)) return 3;
      } else return 3;
    }
    c.nargs = n; c.args = args;
    printf("%d\n", gate_filter(&GATE_POLICY, &c));
  }
  return 0;
}
