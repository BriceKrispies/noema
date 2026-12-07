/* Refused (hidden-os-import): program code, not the executor, calls an OS file function. */
#include <windows.h>
#include <stdio.h>
int main(int argc, char **argv) {
  HANDLE h = CreateFileW(L"secret.txt", GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  printf("%p\n", (void *)h);
  return 0;
}
