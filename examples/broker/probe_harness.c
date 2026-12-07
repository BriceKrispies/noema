/*
 * probe_harness.c: drives the broker's launch directly with settings the C backend cannot admit today
 * (WG-6429): an admitted `--allow-net` (the network capability) and a windowed run.  It has its own `main`
 * and stands in for the runtime's side of the broker (`nrt_*`) with answers read from the environment:
 *   HARNESS_NET=1       the run holds an admitted --allow-net: the AppContainer gets the internetClient capability
 *   HARNESS_WINDOWED=1  the manifest holds a window kind: the Job Object leaves out the desktop and handle limits
 * The worker (the same executable, started by the broker) tries, calling the OS directly: to create a window
 * (hidden, never shown) and the network connections of `probe_net.inc`.  Built by `scripts/broker-probe.sh`
 * without the byte-level check: it is a probe, not a Noema-built executable.
 * The build puts the Winsock headers, `noema_appc.c` and `noema_broker.c` before this file.
 */
#include <stdint.h>

/* the runtime's side, with fixed answers */
const char *nrt_take_switches(int *argc, char **argv) { (void)argc; (void)argv; return NULL; }
int nrt_broker_prologue(void (*prologue)(void)) { (void)prologue; return 1; }
static int harness_net(void) { char b[8]; return GetEnvironmentVariableA("HARNESS_NET", b, 8) > 0 && b[0] == '1'; }
static int harness_windowed(void) { char b[8]; return GetEnvironmentVariableA("HARNESS_WINDOWED", b, 8) > 0 && b[0] == '1'; }
int nrt_adm_count(void) { return harness_net() ? 1 : 0; }
int nrt_adm_get(int i, int *sw, const char **value) { (void)i; *sw = 2; *value = "example.org:443"; return 1; }
int nrt_manifest_has_window(void) { return harness_windowed(); }

static void say(const char *name, int ok, DWORD err) {
  if (ok) printf("%s: ok\n", name);
  else printf("%s: refused %lu\n", name, (unsigned long)err);
  fflush(stdout);
}

static int env_wide(const char *name, wchar_t *out, size_t cap) {
  wchar_t wn[64];
  DWORD n;
  for (size_t i = 0;; i++) { wn[i] = (wchar_t)(unsigned char)name[i]; if (!name[i]) break; }
  n = GetEnvironmentVariableW(wn, out, (DWORD)cap);
  return n > 0 && n < cap;
}

#include "probe_net.inc"

static LRESULT CALLBACK wproc(HWND h, UINT m, WPARAM w, LPARAM l) { return DefWindowProcW(h, m, w, l); }

static void window_probe(void) {
  WNDCLASSEXW c;
  HWND w;
  memset(&c, 0, sizeof c);
  c.cbSize = sizeof c;
  c.lpfnWndProc = wproc;
  c.hInstance = GetModuleHandleW(NULL);
  c.lpszClassName = L"NoemaBrokerProbe";
  if (!RegisterClassExW(&c)) { say("window-register-class", 0, GetLastError()); return; }
  w = CreateWindowExW(0, L"NoemaBrokerProbe", L"probe", WS_OVERLAPPEDWINDOW, 0, 0, 64, 64, NULL, NULL, c.hInstance, NULL);
  if (w == NULL) say("window-create", 0, GetLastError());
  else { say("window-create", 1, 0); DestroyWindow(w); }
}

int main(int argc, char **argv) {
  int code = 0;
  if (nbk_enter(argc, argv, NULL, &code)) return code;
  /* the worker */
  window_probe();
  net_probe();
  return 0;
}
