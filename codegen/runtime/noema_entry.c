/*
 * noema_entry.c: the entry of every Noema-built executable, whoever wrote its `main` (WG-6427).
 *
 * The link adds `-Wl,--wrap=main` and this object: the C start-up code then calls `__wrap_main`,
 * which consumes the access switches (`--allow-read DIR`, `--allow-write DIR`, `--allow-net HOST:PORT`)
 * before the program's own `main` sees its arguments, and calls `__real_main` with the rest.  The
 * switches are handed to the Noema runtime that the executable links (`noema_fx_take_switches`, the
 * effects part's entry to `nrt_take_switches`), which admits them against the embedded authority
 * manifest.  An executable that links no such runtime has nothing to grant: its arguments pass
 * unchanged.  A refused switch ends the run before the program starts (exit code 15).
 */
#include <stdio.h>

extern int __real_main(int argc, char **argv, char **envp);
extern const char *noema_fx_take_switches(int *argc, char **argv) __attribute__((weak));

int __wrap_main(int argc, char **argv, char **envp) {
  if (noema_fx_take_switches != NULL) {
    const char *refused = noema_fx_take_switches(&argc, argv);
    if (refused != NULL) {
      fprintf(stderr, "noema runtime: %s\n", refused);
      fflush(stderr);
      return 15;
    }
  }
  return __real_main(argc, argv, envp);
}
