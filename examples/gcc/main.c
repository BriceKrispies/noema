/* Demo program for noema-gcc-test: compiled and linked inside the sandbox together with rt.c. */
#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern double rt_mix(double a, double b);
extern int32_t rt_wrap(int32_t x);
extern float rt_pun(uint32_t bits);

/* Signed overflow must wrap (-fwrapv): at -O2 without it the comparison folds to 0. */
static int wraps(int x) { return x + 1 < x; }

int main(int argc, char **argv) {
  volatile double a = 0.1, b = 0.2;
  volatile int32_t big = INT32_MAX;
  double m = rt_mix(a, b);
  uint64_t bits;
  uint32_t fbits;
  float f = rt_pun(0x3f800000u);
  memcpy(&bits, &m, sizeof bits);
  memcpy(&fbits, &f, sizeof fbits);
  printf("mix=%016llx\n", (unsigned long long)bits);
  printf("wrap=%d value=%d\n", wraps(big), (int)rt_wrap(big));
  printf("pun=%08x\n", (unsigned)fbits);
  (void)argc; (void)argv;
  return 0;
}
