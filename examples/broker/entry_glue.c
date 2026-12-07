/* The effects part of the synthetic valley-style link of `scripts/broker-probe.sh` (WG-6429): what the Noema effects
 * bundle (`plugins/nyn/runtime/noema_fx_nyn.c`) gives the entry object: the switch parser and the prologue.
 * The bundle's "program" is `main_entry` of `ok_program.c`: it registers a manifest that admits file reads and writes. */
const char *noema_fx_take_switches(int *argc, char **argv) { return nrt_take_switches(argc, argv); }
void noema_fx_prologue(void) { nrt_lib_attach(); (void)nrt_lib_entry(); }
