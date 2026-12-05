/* Process-tree probe for noema-gcc-test (compiled in the sandbox by the gcc tool, then run in it).
 *
 *   noemaspawn.exe tree <probe-denied> <probe-granted> <data-exe> <pinned-file-name>
 *
 * Starts a sleeping child of itself and reports, one line each (flushed, so what was printed
 * survives the kill): whether parent and child can open the two probe files (the child must have
 * the parent's AppContainer token), whether the child is alive, whether an executable that sits in
 * a data-only directory can be started, whether the pinned executable can be started, whether a
 * second sleeping child can be started (process limit).  Then it sleeps; the caller's wall limit
 * must end the whole tree.  Nothing here busy-loops: every wait is Sleep.
 */
#include <windows.h>
#include <stdio.h>
#include <string.h>

static int can_open(const char *p) {
  HANDLE h = CreateFileA(p, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  if (h == INVALID_HANDLE_VALUE) return 0;
  CloseHandle(h);
  return 1;
}

static int start(const char *exe, const char *cmd, HANDLE *out) {
  STARTUPINFOA si; PROCESS_INFORMATION pi;
  memset(&si, 0, sizeof si); si.cb = sizeof si;
  si.dwFlags = STARTF_USESTDHANDLES;
  si.hStdInput = GetStdHandle(STD_INPUT_HANDLE); si.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE); si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
  memset(&pi, 0, sizeof pi);
  char buf[1024]; strncpy(buf, cmd, sizeof buf - 1); buf[sizeof buf - 1] = 0;
  /* inherit handles: the child shares our stdout pipe */
  if (!CreateProcessA(exe, buf, NULL, NULL, TRUE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) return 0;
  CloseHandle(pi.hThread);
  if (out) *out = pi.hProcess; else CloseHandle(pi.hProcess);
  return 1;
}

int main(int argc, char **argv) {
  setvbuf(stdout, NULL, _IONBF, 0);
  if (argc >= 4 && !strcmp(argv[1], "child")) {
    printf("child-open-denied=%d child-open-granted=%d\n", can_open(argv[2]), can_open(argv[3]));
    Sleep(60000);
    return 0;
  }
  if (argc < 6 || strcmp(argv[1], "tree")) { printf("usage\n"); return 2; }
  char self[MAX_PATH]; GetModuleFileNameA(NULL, self, MAX_PATH);
  printf("parent-open-denied=%d parent-open-granted=%d\n", can_open(argv[2]), can_open(argv[3]));
  char cmd[1024];
  snprintf(cmd, sizeof cmd, "\"%s\" child \"%s\" \"%s\"", self, argv[2], argv[3]);
  HANDLE c1 = NULL;
  int s1 = start(self, cmd, &c1);
  printf("child-start=%d\n", s1);
  Sleep(700);
  if (s1) printf("child-alive=%d\n", WaitForSingleObject(c1, 0) == WAIT_TIMEOUT);
  int sd = start(argv[4], "\"data-exe\" sleep", NULL);
  printf("data-exe-start=%d err=%lu\n", sd, sd ? 0UL : GetLastError());
  HANDLE c3 = NULL;
  char pinned[MAX_PATH]; snprintf(pinned, sizeof pinned, "%s", self);
  { char *sl = strrchr(pinned, '\\'); if (sl) sl[1] = 0; }
  strncat(pinned, argv[5], sizeof pinned - strlen(pinned) - 1);
  int sp = start(pinned, "\"pinned-exe\"", &c3);
  printf("pinned-exe-start=%d err=%lu\n", sp, sp ? 0UL : GetLastError());
  { char sys[MAX_PATH]; GetSystemDirectoryA(sys, MAX_PATH); strncat(sys, "\\cmd.exe", sizeof sys - strlen(sys) - 1);
    int sc = start(sys, "cmd.exe /c exit 0", NULL);
    printf("system-exe-start=%d err=%lu\n", sc, sc ? 0UL : GetLastError()); }
  Sleep(700);
  if (sp) printf("pinned-exe-alive=%d\n", WaitForSingleObject(c3, 0) == WAIT_TIMEOUT);
  HANDLE c2 = NULL;
  int s2 = start(self, cmd, &c2);
  Sleep(700);
  printf("second-child-start=%d alive=%d\n", s2, s2 ? (WaitForSingleObject(c2, 0) == WAIT_TIMEOUT) : 0);
  Sleep(60000);
  return 0;
}
