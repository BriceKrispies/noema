/*
 * gx_agree_driver.c: the driver of the graphics-submission agreement (WG-6398).  Appended, after the
 * Vulkan stand-in (`gx_stub.h` and the generated commands), to nyn's executor and to the Noema build;
 * both export `nyn_effect_execute`.  A script on standard input builds a batch and runs it; the output is
 * the Vulkan calls each side made (the stub's log), the results, the handle table and the mapped bytes.
 *
 *   BUF <name> <hex>                       a malloc block
 *   REQ <id> <op> <active> <words> <res> w0 w1 ...   a request (a word of the form &name is that block's address)
 *   HANDLES v0 v1 ...                      the handle table (&name allowed)
 *   STUB <command> <status> [after]        the command answers <status> (a VkResult) after `after` calls
 *   MSG <command> <severity> <types> <n>   the stub raises n validation messages while <command> runs
 *   STUBCLEAR                              every stub answer back to success, no messages
 *   DEV <n>                                the number of physical devices
 *   EXEC <mode>                            nyn_effect_execute over the batch, then the printout
 *   ECHO <text>
 */
#include <stdlib.h>

void *nyn_buffer_alloc(size_t bytes, size_t align, nyn_arena_kind arena_kind) {
  (void)align; (void)arena_kind;
  return calloc(1, bytes > 0 ? bytes : 1u);
}
void nyn_buffer_release(void *ptr, size_t bytes, nyn_arena_kind arena_kind) {
  (void)bytes; (void)arena_kind;
  free(ptr);
}

#ifdef GX_REFERENCE
void *__stdcall nyn_probe_get_module_handle(const char *name) { (void)name; return gx_stub_module_handle_v(); }
nyn_vk_farproc __stdcall nyn_probe_get_proc_address(void *module, const char *name) {
  (void)module;
  return (nyn_vk_farproc)gs_lookup(name);
}
#endif

static struct { char name[32]; uint8_t *data; } gd_bufs[32];
static int gd_nbufs;
static nyn_effect_request gd_reqs[64];
static int gd_nreqs;
static uint64_t gd_handles[64];
static uint64_t gd_nhandles;

static int gd_hexval(int c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  return -1;
}
static void gd_hex(const uint8_t *b, size_t n) {
  size_t i;
  if (n == 0) { putchar('-'); return; }
  for (i = 0; i < n; i++) printf("%02x", b[i]);
}
static uint64_t gd_word(const char *s) {
  if (s[0] == '&') {
    int i;
    for (i = 0; i < gd_nbufs; i++) if (strcmp(gd_bufs[i].name, s + 1) == 0) return (uint64_t)(uintptr_t)gd_bufs[i].data;
    return 0;
  }
  return strtoull(s, NULL, 0);
}

int main(void) {
  static char line[1 << 16];
  setvbuf(stdout, NULL, _IOFBF, 1 << 16);
  while (fgets(line, sizeof line, stdin) != NULL) {
    char *w[32];
    int nw = 0;
    char *p = line;
    size_t len = strlen(line);
    while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) line[--len] = 0;
    while (*p && nw < 32) {
      while (*p == ' ') p++;
      if (!*p) break;
      w[nw++] = p;
      while (*p && *p != ' ') p++;
      if (*p) *p++ = 0;
    }
    if (nw == 0) continue;
    if (strcmp(w[0], "BUF") == 0 && nw >= 3) {
      uint8_t *d = (uint8_t *)calloc(strlen(w[2]) / 2 + 16, 1);
      size_t n = 0;
      const char *s = w[2];
      while (gd_hexval(s[0]) >= 0 && gd_hexval(s[1]) >= 0) { d[n++] = (uint8_t)(gd_hexval(s[0]) * 16 + gd_hexval(s[1])); s += 2; }
      strncpy(gd_bufs[gd_nbufs].name, w[1], 31);
      gd_bufs[gd_nbufs++].data = d;
      printf("ADDR %s %llx\n", w[1], (unsigned long long)(uintptr_t)d);
    } else if (strcmp(w[0], "REQ") == 0 && nw >= 6) {
      nyn_effect_request *r = &gd_reqs[gd_nreqs++];
      int k;
      memset(r, 0, sizeof *r);
      r->id = strtoull(w[1], NULL, 0);
      r->operation = (uint32_t)strtoul(w[2], NULL, 0);
      r->active = (uint8_t)strtoul(w[3], NULL, 0);
      r->payload_words = (uint8_t)strtoul(w[4], NULL, 0);
      r->reserved = (uint16_t)strtoul(w[5], NULL, 0);
      for (k = 0; k < 8 && 6 + k < nw; k++) r->payload[k] = gd_word(w[6 + k]);
    } else if (strcmp(w[0], "HANDLES") == 0) {
      int k;
      gd_nhandles = 0;
      for (k = 1; k < nw; k++) gd_handles[gd_nhandles++] = gd_word(w[k]);
    } else if (strcmp(w[0], "STUB") == 0 && nw >= 3) {
      int slot = gs_slot_of(w[1]);
      if (slot >= 0) {
        gs.status[slot] = (int32_t)strtoll(w[2], NULL, 0);
        gs.fail_after[slot] = nw >= 4 ? (int32_t)strtol(w[3], NULL, 0) : 0;
      } else printf("NOSTUB %s\n", w[1]);
    } else if (strcmp(w[0], "STUBCLEAR") == 0) {
      memset(gs.status, 0, sizeof gs.status);
      memset(gs.fail_after, 0, sizeof gs.fail_after);
      gs.msg_cmd = 0;
      gs.ndev = 1;
      gs.feat = 0;
    } else if (strcmp(w[0], "MSG") == 0 && nw >= 5) {
      int slot = gs_slot_of(w[1]);
      gs.msg_cmd = slot < 0 ? 0u : (uint32_t)slot + 1u;
      gs.msg_sev = (uint32_t)strtoul(w[2], NULL, 0);
      gs.msg_typ = (uint32_t)strtoul(w[3], NULL, 0);
      gs.msg_n = (uint32_t)strtoul(w[4], NULL, 0);
    } else if (strcmp(w[0], "FEAT") == 0 && nw >= 2) {
      gs.feat = (uint32_t)strtoul(w[1], NULL, 0);
    } else if (strcmp(w[0], "DEV") == 0 && nw >= 2) {
      gs.ndev = (uint32_t)strtoul(w[1], NULL, 0);
    } else if (strcmp(w[0], "EXEC") == 0 && nw >= 2) {
      static nyn_effect_result results[64];
      uint64_t got;
      int i2;
      memset(results, 0xAA, sizeof results);
      got = nyn_effect_execute(gd_reqs, (uint64_t)gd_nreqs, NULL, 0, gd_handles, gd_nhandles, results,
                               (uint64_t)gd_nreqs, (int32_t)strtol(w[1], NULL, 0));
      printf("EXEC %llu\n", (unsigned long long)got);
      for (i2 = 0; i2 < gd_nreqs; i2++) {
        printf("RES %d ", i2);
        gd_hex((const uint8_t *)&results[i2], 96);
        putchar(10);
      }
      printf("HANDLES");
      for (i2 = 0; i2 < (int)gd_nhandles; i2++) printf(" %llx", (unsigned long long)gd_handles[i2]);
      putchar(10);
      printf("MAP ");
      gd_hex(gs.mapbuf, 48);
      putchar(10);
      gd_nreqs = 0;
      memset(gs.mapbuf, 0, 48);
    } else if (strcmp(w[0], "ECHO") == 0) {
      printf("ECHO %s\n", nw >= 2 ? w[1] : "");
    }
    fflush(stdout);
  }
  return 0;
}
