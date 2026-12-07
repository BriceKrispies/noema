/* The host program of the synthetic valley-style link (WG-6429): echoes standard input to standard output,
 * prints its arguments (the switches were consumed before this `main`), writes a line to standard error and
 * exits with the code named by its first argument (any 32-bit value, as C `strtoul` reads it).  It calls no OS function of its own. */
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
  char line[256];
  for (int i = 1; i < argc; i++) printf("arg %d: %s\n", i, argv[i]);
  while (fgets(line, sizeof line, stdin)) printf("stdin: %s", line);
  fprintf(stderr, "stderr line\n");
  return argc > 1 ? (int)strtoul(argv[1], NULL, 0) : 0;
}
