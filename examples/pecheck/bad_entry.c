/* Refused (entry-point): the entry point is not the toolchain's start-up symbol.  Linked with `-Wl,-e,evil_start`
 * (and without the C library's start-up code running first). */
#include <stdio.h>
#include <stdlib.h>
void evil_start(void) { exit(puts("evil") < 0); }
int main(int argc, char **argv) { return 0; }
