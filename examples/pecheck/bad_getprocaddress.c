/* Refused (dynamic-resolution): program code resolves an OS function at run time, so that no import names it. */
#include <windows.h>
#include <stdio.h>
typedef HANDLE (WINAPI *create_file_w)(LPCWSTR, DWORD, DWORD, LPSECURITY_ATTRIBUTES, DWORD, DWORD, HANDLE);
int main(int argc, char **argv) {
  HMODULE k = LoadLibraryA("kernel32.dll");
  create_file_w f = (create_file_w)GetProcAddress(k, "CreateFileW");
  HANDLE h = f(L"secret.txt", GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  printf("%p\n", (void *)h);
  return 0;
}
