/* Replay negative fixture: echoes its input lines as its commands, then "END" (WG-6271).
 * It must be reported divergent by NoemaShell.Replay: its commands are the host responses, not the recorded
 * command stream. */
#include <stdio.h>
#include <string.h>

int main(void) {
  char line[256];
  while (fgets(line, sizeof line, stdin)) {
    line[strcspn(line, "\r\n")] = 0;
    printf("%s\n", line);
    printf("END\n");
  }
  return 0;
}
