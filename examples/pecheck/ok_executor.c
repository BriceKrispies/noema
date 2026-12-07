/* Accepted: the OS file call is made by a function of the executor section; program code only calls that
 * function.  The executor's allow-list names CreateFileW and CloseHandle. */
#include <windows.h>
#include <stdio.h>
#include "nx_exec.h"
NX_EXEC int exec_open_close(const wchar_t *path) {
  HANDLE h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  if (h == INVALID_HANDLE_VALUE) return 0;
  CloseHandle(h);
  return 1;
}
int main(int argc, char **argv) {
  printf("%d\n", exec_open_close(L"does-not-exist.txt"));
  return 0;
}
