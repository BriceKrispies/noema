/* Driver for the stack-depth example (codegen/examples/TailStack.lean, WG-6270).
   Expected output: wrap(10^7) = 1 and sw(1,2,10^7+1) = 2, in constant stack. */
#include <stdio.h>
#include <stdint.h>

uint8_t wrap(uint64_t n) __asm__("wrap");
uint64_t sw(uint64_t x, uint64_t y, uint64_t n) __asm__("sw");

int main(void) {
  printf("wrap(10^7) = %u\n", (unsigned)wrap(10000000ull));
  printf("sw(1,2,10^7+1) = %llu\n", (unsigned long long)sw(1, 2, 10000001ull));
  return 0;
}
