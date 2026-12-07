/*
 * probe_os.c: the program of the OS-level probe of the broker (WG-6429).  NOT a Noema-built program:
 * it is the "program" part of a C-backend executable (the runtime, the executor and the broker come
 * before it, `scripts/broker-probe.sh`), written by hand so that it calls the operating system
 * DIRECTLY (CreateFileW, Winsock) and never asks the command gate.  Whatever it is refused is refused
 * by the OS alone: the gate is bypassed.  The byte-level check refuses this very executable (hidden
 * OS imports), which is the check working; the probe is built without it.
 *
 * Its prologue registers a manifest that admits any `--allow-read` and `--allow-write`, then
 * `nrt_auth_done`, as a generated program's prologue does.  What it tries is named by the
 * environment (the broker forwards the environment to the worker):
 *   PROBE_OUTSIDE_FILE   an existing file outside every granted directory: read, then open for write
 *   PROBE_OUTSIDE_DIR    a directory outside every granted directory: create a file in it
 *   PROBE_IN_DIR         a directory that may be granted: read PROBE_IN_DIR\in.txt, create PROBE_IN_DIR\new.txt
 * and, always, the program's own file, an outgoing connection to 1.1.1.1:443 and, when PROBE_NET_PORT is
 * set, a connection to a loopback listener of another process.  PROBE_CRASH=1 dereferences
 * null (the broker reports the exception code); PROBE_ALLOC=N asks for N GiB of committed memory (the
 * Job Object's limit is 8 GiB).
 * It prints one line per attempt: `<name>: ok` or `<name>: refused <win32 error>`.
 */
/* the build puts `#include <winsock2.h>` before the runtime (windows.h would otherwise bring in winsock.h) */

#ifndef NRT_MANIFEST_BIT
#define NRT_MANIFEST_BIT 0x100u
#endif

static void say(const char *name, int ok, DWORD err) {
  if (ok) printf("%s: ok\n", name);
  else printf("%s: refused %lu\n", name, (unsigned long)err);
  fflush(stdout);
}

static void try_open(const char *name, const wchar_t *path, DWORD access, DWORD disp) {
  HANDLE h = CreateFileW(path, access, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, disp, FILE_ATTRIBUTE_NORMAL, NULL);
  if (h == INVALID_HANDLE_VALUE) say(name, 0, GetLastError());
  else { CloseHandle(h); say(name, 1, 0); }
}

static int env_wide(const char *name, wchar_t *out, size_t cap) {
  DWORD n = GetEnvironmentVariableW(NULL, NULL, 0);
  wchar_t wn[64];
  (void)n;
  for (size_t i = 0;; i++) { wn[i] = (wchar_t)(unsigned char)name[i]; if (!name[i]) break; }
  n = GetEnvironmentVariableW(wn, out, (DWORD)cap);
  return n > 0 && n < cap;
}

#include "probe_net.inc"

uint8_t *main_entry(void) {
  wchar_t path[1024], file[1100], self[1024];
  for (unsigned k = 24; k <= 28; k++) nrt_auth_cap(k | NRT_MANIFEST_BIT, 0);
  nrt_auth_done();
  if (GetModuleFileNameW(NULL, self, 1024)) try_open("read-own-executable", self, GENERIC_READ, OPEN_EXISTING);
  if (env_wide("PROBE_OUTSIDE_FILE", path, 1024)) {
    try_open("read-outside-file", path, GENERIC_READ, OPEN_EXISTING);
    try_open("write-outside-file", path, GENERIC_WRITE, OPEN_EXISTING);
  }
  if (env_wide("PROBE_OUTSIDE_DIR", path, 1024)) {
    swprintf(file, 1100, L"%ls\\probe-created.txt", path);
    try_open("create-outside-dir", file, GENERIC_WRITE, CREATE_ALWAYS);
  }
  if (env_wide("PROBE_IN_DIR", path, 1024)) {
    swprintf(file, 1100, L"%ls\\in.txt", path);
    try_open("read-in-dir", file, GENERIC_READ, OPEN_EXISTING);
    swprintf(file, 1100, L"%ls\\new.txt", path);
    try_open("create-in-dir", file, GENERIC_WRITE, CREATE_ALWAYS);
  }
  if (env_wide("PROBE_ALLOC", path, 1024)) {
    SIZE_T gib = (SIZE_T)_wtoi(path);
    void *m = VirtualAlloc(NULL, gib << 30, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
    say("alloc-commit", m != NULL, GetLastError());
  }
  net_probe();
  if (env_wide("PROBE_CRASH", path, 1024)) { fflush(stdout); *(volatile int *)0 = 1; }
  nrt_exit(0);
  return NULL;
}
