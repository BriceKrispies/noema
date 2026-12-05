/* Replay stand-in that computes its commands (WG-6271 test fixture, not part of the product).
 * Input line "a b" (two integers) -> commands "sum a+b" and "prod a*b", then "END".
 * The same function is `standCompute` in NoemaTests/ReplayTest.lean. */
#include <stdio.h>

int main(void) {
  char line[256];
  while (fgets(line, sizeof line, stdin)) {
    long long a = 0, b = 0;
    if (sscanf(line, "%lld %lld", &a, &b) != 2) { printf("bad input\n"); }
    else { printf("sum %lld\n", a + b); printf("prod %lld\n", a * b); }
    printf("END\n");
  }
  return 0;
}
