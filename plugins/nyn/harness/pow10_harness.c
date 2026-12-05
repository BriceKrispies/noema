/* Harness for emitted valley functions without runtime calls (WG-6252).
   Linked with the C the emitter produced for the three pow10 functions; prints one line per
   sample input.  noema-cemit-probe compares every line with the value the Noema reference
   machine computes for the same input (kernel u64 / IEEE binary64 / binary32 primitives). */
#include <stdint.h>
#include <stdio.h>
#include <string.h>

extern uint64_t pow10_u64(uint64_t) __asm__("nyn.engine.camera.ncam.pow10_u64");
extern double pow10_exact(uint64_t) __asm__("nyn.engine.camera.ncam.pow10_exact");
extern float pow10_f32(uint32_t) __asm__("nyn.engine.input.bindings_text.pow10_f32");

int main(void) {
  for (uint64_t k = 0; k <= 25; k++)
    printf("u64 %llu %llu\n", (unsigned long long)k, (unsigned long long)pow10_u64(k));
  for (uint64_t k = 0; k <= 330; k += 11) {
    double d = pow10_exact(k);
    uint64_t b;
    memcpy(&b, &d, 8);
    printf("f64 %llu %llu\n", (unsigned long long)k, (unsigned long long)b);
  }
  for (uint32_t k = 0; k <= 50; k++) {
    float f = pow10_f32(k);
    uint32_t b;
    memcpy(&b, &f, 4);
    printf("f32 %u %u\n", k, b);
  }
  return 0;
}
