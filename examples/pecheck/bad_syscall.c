/* Refused (syscall-instruction): program code holds a system-call instruction (`syscall`) and an `int 2e`. */
#include <stdio.h>
__attribute__((noinline)) long raw_syscall(long n) {
  long r;
  __asm__ volatile("syscall" : "=a"(r) : "a"(n) : "rcx", "r11", "memory");
  return r;
}
__attribute__((noinline)) long raw_int2e(long n) {
  long r;
  __asm__ volatile("int $0x2e" : "=a"(r) : "a"(n) : "memory");
  return r;
}
int main(int argc, char **argv) {
  if (argc > 7) printf("%ld %ld\n", raw_syscall(argc), raw_int2e(argc));
  return 0;
}
