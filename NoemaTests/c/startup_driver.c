/*
 * startup_driver.c: the driver of `noema-startup-test` (WG-6427).  Appended after the Noema runtime
 * (noema_rt.c, noema_win.c, noema_fx_file.c, built with NRT_LIBRARY).  It runs what a Noema-built
 * executable's `main` and prologue do, in the same order, and prints what an observer sees:
 *
 *   1. `nrt_take_switches` over the command line (the switches are read before the program's prologue);
 *   2. the prologue: the authority manifest on standard input, one capability per line, installed as
 *      the program's prologue does (`nrt_auth_cap` with the kind or-ed with 0x100, then its path
 *      components), then `nrt_auth_done`:
 *          M <kind> any
 *          M <kind> path <component> ...
 *          G <kind>          a compiled-in grant of that kind (refused for the file and network kinds)
 *   3. `GRANTS <json>` (the grant set, rendered as Noema.Authority.Policy.render) and one `A <arg>`
 *      line per argument that was not a switch.
 *
 * A refused switch ends the run as the real `main` does: `noema runtime: <text>` on standard error,
 * exit code 15.
 */
#ifdef _WIN32
#include <io.h>
#include <fcntl.h>
#endif

uint8_t *main_entry(void) { return NULL; }

int main(int argc, char **argv) {
  static char line[8192];
  nrt_stack_base = (uintptr_t)__builtin_frame_address(0);
#ifdef _WIN32
  _setmode(_fileno(stdout), _O_BINARY);
  _setmode(_fileno(stdin), _O_BINARY);
  _setmode(_fileno(stderr), _O_BINARY);
#endif
  {
    const char *sw = nrt_take_switches(&argc, argv);
    if (sw != NULL) { fprintf(stderr, "noema runtime: %s\n", sw); return 15; }
  }
  while (fgets(line, sizeof line, stdin) != NULL) {
    char *w[64];
    int nw = 0;
    char *p = line;
    size_t len = strlen(line);
    while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) line[--len] = 0;
    while (*p && nw < 64) {
      while (*p == ' ') p++;
      if (!*p) break;
      w[nw++] = p;
      while (*p && *p != ' ') p++;
      if (*p) *p++ = 0;
    }
    if (nw >= 3 && strcmp(w[0], "M") == 0) {
      uint64_t kind = strtoull(w[1], NULL, 10);
      if (strcmp(w[2], "any") == 0) nrt_auth_cap(kind | 0x100u, 0);
      else {
        nrt_auth_cap(kind | 0x100u, 2);
        for (int i = 3; i < nw; i++) {
          char *c = (char *)malloc(strlen(w[i]) + 1);
          strcpy(c, w[i]);
          nrt_auth_comp((const uint8_t *)c, strlen(c));
        }
      }
    } else if (nw >= 2 && strcmp(w[0], "G") == 0) {
      nrt_auth_cap(strtoull(w[1], NULL, 10), 0);
    }
  }
  nrt_auth_done();
  fputs("GRANTS ", stdout);
  nrt_print_grants(stdout);
  fputc('\n', stdout);
  for (int i = 1; i < argc; i++) printf("A %s\n", argv[i]);
  return 0;
}
