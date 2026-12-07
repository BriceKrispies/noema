/* Refused (dynamic-resolution): a function of the broker's section resolves an OS function at run time
 * (`GetProcAddress`), which its allow-list does not name.  The broker holds no dynamic resolution: the
 * network capability is built from a well-known SID string. */
#include "../../codegen/runtime/noema_rt.c"
#include "../../codegen/runtime/noema_win.c"
#include "../../codegen/runtime/noema_fx_file.c"
#include "../../codegen/runtime/noema_appc.c"
#include "../../codegen/runtime/noema_broker.c"
__attribute__((section(".nxbroker"), noinline)) int broker_resolves(void) {
  HMODULE k = LoadLibraryA("kernel32.dll");
  return GetProcAddress(k, "CreateFileW") != NULL;
}
uint8_t *main_entry(void) {
  nrt_auth_done();
  return nrt_mk_int(broker_resolves());
}
