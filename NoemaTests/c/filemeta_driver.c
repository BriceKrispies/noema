/*
 * filemeta_driver.c: the driver of `noema-filemeta-test` (WG-6519).  Appended after the Noema runtime
 * (noema_rt.c, noema_win.c, noema_fx_file.c, built with NRT_LIBRARY).  It starts as a Noema-built
 * executable does (`nrt_take_switches`, then a prologue whose manifest holds host.file.meta (33) and
 * host.file.list (34) at any root, then `nrt_auth_done`), performs one request through `nrt_perform`
 * (the authority decision and the executor, exactly as a program's `perform`) and prints the answer:
 *
 *   driver meta <follow> <hex path> [switches]     host.file.meta(FileMeta(path, follow))
 *   driver list <hex path> [switches]              host.file.list(path)
 *
 * The path is the hex of its UTF-8 bytes: a command line reaches `main` in the system's code page, which
 * cannot carry every name.
 *
 * The answer is one line `OUT <status> <os> <hex of data>`.  A denied request ends the run with the
 * runtime's structured outcome (exit code 12), as in a real program.
 */
#ifdef _WIN32
#include <io.h>
#include <fcntl.h>
#endif

uint8_t *main_entry(void) { return NULL; }

static int hexval(char c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : -1; }

/* the string whose UTF-8 bytes the hex text spells */
static V mk_str(const char *h) {
  size_t n = strlen(h) / 2;
  uint8_t *b = (uint8_t *)malloc(n + 1);
  for (size_t i = 0; i < n; i++) b[i] = (uint8_t)(hexval(h[2 * i]) * 16 + hexval(h[2 * i + 1]));
  b[n] = 0;
  return nrt_mk_str(b, n);
}

int main(int argc, char **argv) {
  static const char hex[] = "0123456789abcdef";
  V arg, r;
  const char *op;
  nrt_stack_base = (uintptr_t)__builtin_frame_address(0);
#ifdef _WIN32
  _setmode(_fileno(stdout), _O_BINARY);
#endif
  {
    const char *sw = nrt_take_switches(&argc, argv);
    if (sw != NULL) { fprintf(stderr, "noema runtime: %s\n", sw); return 15; }
  }
  nrt_auth_cap(33 | 0x100u, 0);
  nrt_auth_cap(34 | 0x100u, 0);
  nrt_auth_done();
  if (argc >= 4 && strcmp(argv[1], "meta") == 0) {
    op = "host.file.meta";
    arg = nrt_con2(0, (const uint8_t *)"host.FileMeta", mk_str(argv[3]), nrt_mk_int(atoi(argv[2])));
  } else if (argc >= 3 && strcmp(argv[1], "list") == 0) {
    op = "host.file.list";
    arg = mk_str(argv[2]);
  } else {
    fprintf(stderr, "usage: driver meta <follow> <path> | list <path>\n");
    return 2;
  }
  r = nrt_perform((const uint8_t *)op, strlen(op), arg);
  {
    V *fs = (V *)O(r)->p;
    uint64_t n = 0;
    const uint8_t *d = bytesof(fs[2], &n);
    printf("OUT %lld %lld ", (long long)O(fs[0])->n2, (long long)O(fs[1])->n2);
    for (uint64_t i = 0; i < n; i++) { putchar(hex[d[i] >> 4]); putchar(hex[d[i] & 15]); }
    putchar('\n');
  }
  return 0;
}
