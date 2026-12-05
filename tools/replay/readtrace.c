/* Replay negative fixture: tries to read the trace file named in argv[1] and echoes it (WG-6271).
 * Under the sandbox the trace is outside every grant, so the open is denied: the program prints DENIED and
 * exits 3, and the run is refused.  Were the trace readable, its lines would not be a command stream either. */
#include <stdio.h>

int main(int argc, char **argv) {
  if (argc < 2) return 2;
  FILE *f = fopen(argv[1], "rb");
  if (!f) { printf("DENIED\n"); return 3; }
  char buf[4096]; size_t n;
  while ((n = fread(buf, 1, sizeof buf, f)) > 0) fwrite(buf, 1, n, stdout);
  fclose(f);
  printf("END\n");
  return 0;
}
