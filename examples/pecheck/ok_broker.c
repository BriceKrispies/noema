/* Accepted (WG-6429): the C backend's runtime, the executor and the broker, with a program that touches no OS
 * function.  The broker's functions are in the section ".nxbroker" and are held to the broker role's allow-list. */
#include "../../codegen/runtime/noema_rt.c"
#include "../../codegen/runtime/noema_win.c"
#include "../../codegen/runtime/noema_fx_file.c"
#include "../../codegen/runtime/noema_appc.c"
#include "../../codegen/runtime/noema_broker.c"
#include "../broker/ok_program.c"
