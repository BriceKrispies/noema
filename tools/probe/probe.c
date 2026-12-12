/* Sandbox probe: attempts one operation and prints ALLOWED or DENIED <error>.
 * Built by scripts/sandbox-demo.sh with gcc (static, so it needs no DLLs beyond system ones).
 *   probe read <path>          open and read one byte of a file
 *   probe tcp <ip> <port>      TCP connect
 *   probe pipe <name>          open a named pipe for reading (render-serve.ps1 -PipeProbe uses it as a stand-in)
 *   probe spawn                run cmd.exe /c echo hi
 *   probe env <NAME>           print an environment variable (ALLOWED if set)
 *   probe write <dir>          create a file inside a directory
 *   probe alloc <MiB>          commit and touch that much memory
 *   probe spin                 busy loop forever (CPU limit test)
 *   probe sleep                sleep forever (wall timeout test)
 */
#include <winsock2.h>
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int denied(const char *what) { printf("DENIED %s (win32 error %lu)\n", what, GetLastError()); return 1; }

int main(int argc, char **argv) {
  if (argc < 2) { puts("usage"); return 2; }
  const char *m = argv[1];
  if (!strcmp(m, "flood") && argc >= 3) { /* write N MiB of 'x' lines to stdout (WG-6742: the output cap) */
    static char line[1024]; memset(line, 'x', sizeof line - 1); line[sizeof line - 1] = '\n';
    long mib = atol(argv[2]);
    for (long i = 0; i < mib * 1024; i++) fwrite(line, 1, sizeof line, stdout);
    fflush(stdout); return 0;
  }
  if (!strcmp(m, "read") && argc >= 3) {
    HANDLE h = CreateFileA(argv[2], GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return denied("open");
    char c; DWORD n; BOOL ok = ReadFile(h, &c, 1, &n, NULL); CloseHandle(h);
    if (!ok) return denied("read");
    puts("ALLOWED"); return 0;
  }
  if (!strcmp(m, "pipe") && argc >= 3) { /* open a named pipe by name (the events pipe of render-serve.ps1) */
    HANDLE h = CreateFileA(argv[2], GENERIC_READ, 0, NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return denied("open pipe");
    CloseHandle(h);
    puts("ALLOWED"); return 0;
  }
  if (!strcmp(m, "tcp") && argc >= 4) {
    WSADATA d; if (WSAStartup(MAKEWORD(2, 2), &d)) return denied("WSAStartup");
    SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCKET) { printf("DENIED socket (wsa error %d)\n", WSAGetLastError()); return 1; }
    struct sockaddr_in a; memset(&a, 0, sizeof a); a.sin_family = AF_INET; a.sin_port = htons((u_short)atoi(argv[3]));
    a.sin_addr.s_addr = inet_addr(argv[2]);
    u_long nb = 1; ioctlsocket(s, FIONBIO, &nb);
    int r = connect(s, (struct sockaddr *)&a, sizeof a);
    if (r != 0 && WSAGetLastError() == WSAEWOULDBLOCK) {
      fd_set w, e; FD_ZERO(&w); FD_ZERO(&e); FD_SET(s, &w); FD_SET(s, &e);
      struct timeval tv = { 3, 0 };
      select(0, NULL, &w, &e, &tv);
      if (FD_ISSET(s, &w)) r = 0;
      else { int err = 0, l = sizeof err; getsockopt(s, SOL_SOCKET, SO_ERROR, (char *)&err, &l); printf("DENIED connect (wsa error %d)\n", err); return 1; }
    }
    if (r != 0) { printf("DENIED connect (wsa error %d)\n", WSAGetLastError()); return 1; }
    puts("ALLOWED"); return 0;
  }
  if (!strcmp(m, "spawn")) {
    STARTUPINFOA si; PROCESS_INFORMATION pi; memset(&si, 0, sizeof si); si.cb = sizeof si;
    char cmd[] = "cmd.exe /c echo hi";
    if (!CreateProcessA(NULL, cmd, NULL, NULL, FALSE, CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) return denied("CreateProcess");
    DWORD ec = 99; if (WaitForSingleObject(pi.hProcess, 5000) == WAIT_OBJECT_0) GetExitCodeProcess(pi.hProcess, &ec);
    if (ec != 0) { printf("DENIED child exited %lu\n", ec); return 1; }
    puts("ALLOWED"); return 0;
  }
  if (!strcmp(m, "env") && argc >= 3) {
    char b[1024]; DWORD n = GetEnvironmentVariableA(argv[2], b, sizeof b);
    if (n == 0) { puts("DENIED variable not set"); return 1; }
    printf("ALLOWED %s=%s\n", argv[2], b); return 0;
  }
  if (!strcmp(m, "write") && argc >= 3) {
    char p[1024]; snprintf(p, sizeof p, "%s\\probe-write.txt", argv[2]);
    HANDLE h = CreateFileA(p, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return denied("create");
    DWORD n; WriteFile(h, "x", 1, &n, NULL); CloseHandle(h);
    puts("ALLOWED"); return 0;
  }
  if (!strcmp(m, "alloc") && argc >= 3) {
    size_t sz = (size_t)atoll(argv[2]) * 1024 * 1024;
    char *p = (char *)VirtualAlloc(NULL, sz, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
    if (!p) return denied("VirtualAlloc");
    for (size_t i = 0; i < sz; i += 4096) p[i] = 1;
    puts("ALLOWED"); return 0;
  }
  if (!strcmp(m, "spin")) { volatile unsigned long long x = 0; for (;;) x++; }
  if (!strcmp(m, "sleep")) { Sleep(INFINITE); }
  puts("bad mode"); return 2;
}
