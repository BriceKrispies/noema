/* Refused (writable-executable-section): the object defines a section that is both writable and executable. */
#include <stdio.h>
__asm__(".section .wxsec,\"xrw\"\n"
        ".globl wx_buf\n"
        "wx_buf:\n"
        ".fill 64,1,0x90\n"
        "ret\n"
        ".text\n");
extern unsigned char wx_buf[];
int main(int argc, char **argv) {
  printf("%p\n", (void *)wx_buf);
  return 0;
}
