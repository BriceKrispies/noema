/* Refused (executable-memory): program code makes memory executable. */
#include <windows.h>
#include <stdio.h>
#include <string.h>
static unsigned char buf[4096];
int main(int argc, char **argv) {
  DWORD old = 0;
  buf[0] = 0xC3;
  if (!VirtualProtect(buf, sizeof buf, PAGE_EXECUTE_READWRITE, &old)) return 1;
  ((void (*)(void))buf)();
  puts("ran");
  return 0;
}
