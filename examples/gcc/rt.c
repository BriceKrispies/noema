/* The separate "runtime" translation unit of the gcc demo (compiled with -O2 -fwrapv
   -fno-strict-aliasing -ffp-contract=off together with main.c). */
#include <stdint.h>

/* a*b + 0.3: with fused multiply-add contraction the bits could differ; -ffp-contract=off pins them. */
double rt_mix(double a, double b) { return a * b + 0.3; }

int32_t rt_wrap(int32_t x) { return x + 1; }

/* Type punning through a pointer: defined only with -fno-strict-aliasing. */
float rt_pun(uint32_t bits) {
  float f = 0.0f;
  uint32_t *p = (uint32_t *)&f;
  *p = bits;
  return f;
}
