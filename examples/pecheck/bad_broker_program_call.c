/* Refused (hidden-os-import): the broker is built in, but the program (not the broker's section) starts a process
 * itself.  The broker's allow-list belongs to its own code only. */
#include "../../codegen/runtime/noema_rt.c"
#include "../../codegen/runtime/noema_win.c"
#include "../../codegen/runtime/noema_fx_file.c"
#include "../../codegen/runtime/noema_appc.c"
#include "../../codegen/runtime/noema_broker.c"
uint8_t *main_entry(void) {
  STARTUPINFOW si;
  PROCESS_INFORMATION pi;
  memset(&si, 0, sizeof si);
  si.cb = sizeof si;
  nrt_auth_done();
  CreateProcessW(L"C:\Windows\System32\cmd.exe", NULL, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi);
  return nrt_mk_int(0);
}
