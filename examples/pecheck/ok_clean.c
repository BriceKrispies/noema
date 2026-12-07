/* Accepted: program code that calls only the C library's plain functions and writes to standard output. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc, char **argv) {
  char *p = (char *)malloc(16);
  if (p == NULL) return 1;
  memcpy(p, "clean\n", 7);
  fputs(p, stdout);
  free(p);
  return argc > 5 ? 2 : 0;
}
