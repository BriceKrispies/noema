/* Native oracle of the Ghidra agreement (WG-6578).  Maps the target executable's own image (LoadLibraryEx with
   DONT_RESOLVE_DLL_REFERENCES: no import is resolved and no entry point runs) and calls the functions at their
   link-map addresses on the recorded inputs.  usage: harness IMAGE.exe CASES.txt BASE_VA
   Each case line is `SYMBOL SIG ARG... RVA`: the driver appends the function's RVA (hex) as the last field.  Output:
   `INDEX RESULT` with the result as a bit pattern in hex.  Win64 calling convention: the C compiler passes each
   argument by its type, so the table lists the signatures that occur. */
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef uint64_t T_q; typedef uint32_t T_d; typedef uint8_t T_b; typedef float T_f; typedef double T_D;
static T_q in_q(uint64_t x) { return x; }
static T_d in_d(uint64_t x) { return (T_d)x; }
static T_b in_b(uint64_t x) { return (T_b)x; }
static T_f in_f(uint64_t x) { uint32_t u = (uint32_t)x; T_f r; memcpy(&r, &u, 4); return r; }
static T_D in_D(uint64_t x) { T_D r; memcpy(&r, &x, 8); return r; }
static uint64_t out_q(T_q x) { return x; }
static uint64_t out_d(T_d x) { return x; }
static uint64_t out_b(T_b x) { return x; }
static uint64_t out_f(T_f x) { uint32_t u; memcpy(&u, &x, 4); return u; }
static uint64_t out_D(T_D x) { uint64_t u; memcpy(&u, &x, 8); return u; }

#define C1(S, R, A) if (!strcmp(sig, S)) { T_##R (*fn)(T_##A) = (T_##R (*)(T_##A))p; res = out_##R(fn(in_##A(a[0]))); }
#define C2(S, R, A, B) if (!strcmp(sig, S)) { T_##R (*fn)(T_##A, T_##B) = (T_##R (*)(T_##A, T_##B))p; res = out_##R(fn(in_##A(a[0]), in_##B(a[1]))); }
#define C3(S, R, A, B, C) if (!strcmp(sig, S)) { T_##R (*fn)(T_##A, T_##B, T_##C) = (T_##R (*)(T_##A, T_##B, T_##C))p; res = out_##R(fn(in_##A(a[0]), in_##B(a[1]), in_##C(a[2]))); }

int main(int argc, char **argv) {
  if (argc < 4) return 2;
  HMODULE m = LoadLibraryExA(argv[1], 0, DONT_RESOLVE_DLL_REFERENCES);
  if (!m) { printf("LOADFAIL %lu\n", GetLastError()); return 3; }
  /* the image may load away from its preferred base (BASE_VA); the code is RIP-relative, relocations are applied */
  fprintf(stderr, "image base %llx (preferred %s)", (unsigned long long)(uintptr_t)m, argv[3]);
  FILE *f = fopen(argv[2], "r");
  if (!f) return 5;
  char line[1024];
  int idx = 0;
  while (fgets(line, sizeof line, f)) {
    char *tok[16]; int n = 0;
    for (char *t = strtok(line, " \r\n"); t && n < 16; t = strtok(0, " \r\n")) tok[n++] = t;
    if (n < 3) continue;
    const char *sig = tok[1];
    uint64_t a[4] = {0, 0, 0, 0};
    for (int i = 2; i < n - 1 && i - 2 < 4; i++) a[i - 2] = strtoull(tok[i], 0, 16);
    uint64_t rva = strtoull(tok[n - 1], 0, 16);
    void *p = (void *)((uintptr_t)m + rva);
    uint64_t res = 0; int known = 1; 
    if (0) {}
    else C1("q>q", q, q) else C1("q>D", D, q) else C1("d>f", f, d) else C2("dd>f", f, d, d)
    else C1("b>b", b, b) else C1("b>d", d, b) else C1("d>d", d, d) else C2("dd>d", d, d, d)
    else C2("qq>q", q, q, q) else C1("D>D", D, D) else C1("D>b", b, D) else C1("f>f", f, f) else C1("f>b", b, f)
    else C3("DDD>D", D, D, D, D) else C3("fff>f", f, f, f, f) else C1("d>q", q, d) else C2("dd>q", q, d, d)
    else C1("q>q", q, q) else known = 0;
    printf("%d %s%llx\n", idx, known ? "" : "UNKNOWN-SIG ", (unsigned long long)res);
    fflush(stdout); idx++;
  }
  return 0;
}
