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
 *
 * WG-6429: this object also holds the broker.  The build concatenates `noema_appc.c`, `noema_broker.c`
 * and this file into one translation unit; `__wrap_main` first calls `nbk_enter`, which returns 1 with the exit
 * code of a run it supervised (the worker ran in an AppContainer) or 0 to run the program here.
 */
#include <stdio.h>

extern int __real_main(int argc, char **argv, char **envp);
/* The effects part's entries are replaced by its own definitions when it has them.  These are the weak
 * defaults (a weak undefined reference does not link with the PE linker): no switch parsed, no prologue. */
__attribute__((weak, noinline)) const char *noema_fx_take_switches(int *argc, char **argv) { (void)argc; (void)argv; return NULL; }
/* the effects part's entry that runs the program's prologue up to its authority admission (the broker needs it) */
__attribute__((weak, noinline)) void noema_fx_prologue(void) {}

int __wrap_main(int argc, char **argv, char **envp) {
  /* WG-6429: the executable starts as a broker (`noema_broker.c`, which the build puts before this text):
   * outside an AppContainer it re-launches itself inside one that holds only the switched directories */
  {
    int code = 0;
    if (nbk_enter(argc, argv, noema_fx_prologue, &code)) return code;
  }
  {
    const char *refused = noema_fx_take_switches(&argc, argv);
    if (refused != NULL) {
      fprintf(stderr, "noema runtime: %s\n", refused);
      fflush(stderr);
      return 15;
    }
  }
  return __real_main(argc, argv, envp);
}
