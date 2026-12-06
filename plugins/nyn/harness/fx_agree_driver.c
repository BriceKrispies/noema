/*
 * fx_agree_driver.c: the agreement driver of nyn's file and write families (WG-6308).
 *
 * The same text is appended to two translation units: nyn's own executor (`nyn_effects.c` with its
 * headers inlined, the reference) and the Noema part (`noema_fx_nyn.c` and the Noema runtime). Both
 * export `nyn_effect_dispatch_commands`, `nyn_program_dispatch` and `nyn_program_take_results`, which
 * is all this driver calls. It reads a script on standard input, performs it and prints what an
 * observer sees: the number of events queued, each event, and file contents. Equal transcripts from
 * the two builds are the agreement. Addresses are never printed: a descriptor is printed as the
 * bytes of the block it names.
 *
 * Script lines (all arguments are single tokens):
 *   BUF <name> <hex|->                a malloc block holding the bytes
 *   Q <events> <bytes>                the capacity of the next queue
 *   CMD <family> <kind> <id> <spec>   one command; spec is `-` or comma-separated `h:<hex>` / `a:<buf>`
 *                                     (`a:` is the 8-byte address of a buffer)
 *   RAW <family> <kind> <id> <offset> <length>  a command with an arbitrary payload range
 *   RUN                               nyn_effect_dispatch_commands over the commands, then clear them
 *   PRUN                              nyn_program_dispatch over the commands, then clear them
 *   TAKE [<events> <bytes>]           nyn_program_take_results into a batch that already holds that much
 *   WAIT <ms>                         sleep
 *   DUMP <hexpath>                    the file's bytes (hex) or MISSING
 *   ECHO <text>                       a marker line
 */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

__declspec(dllimport) void __stdcall Sleep(unsigned long ms);

void *nyn_buffer_alloc(size_t bytes, size_t align, nyn_arena_kind arena_kind) {
  (void)align; (void)arena_kind;
  return malloc(bytes > 0 ? bytes : 1u);
}
void nyn_buffer_release(void *ptr, size_t bytes, nyn_arena_kind arena_kind) {
  (void)bytes; (void)arena_kind;
  free(ptr);
}

#define DR_MAX_CMDS 64
#define DR_MAX_BUFS 32

static struct { char name[32]; uint8_t *data; size_t len; } dr_bufs[DR_MAX_BUFS];
static int dr_nbufs;
static nyn_program_envelope dr_cmds[DR_MAX_CMDS];
static int dr_ncmds;
static uint8_t dr_arena[1 << 20];
static uint32_t dr_arena_len;
static uint32_t dr_qcap = 256, dr_qbytes = 65536;
static nyn_effect_request br_reqs[64];
static int br_nreqs;
static uint8_t br_arena[4096];
static uint64_t br_arena_len;
static uint64_t br_handles[64];
static uint64_t br_nhandles;
static nyn_program_batch dr_batch;

static int hexval(int c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return -1;
}

static size_t dr_unhex(const char *s, uint8_t *out) {
  size_t n = 0;
  if (s[0] == '-' && s[1] == 0) return 0;
  while (hexval(s[0]) >= 0 && hexval(s[1]) >= 0) {
    out[n++] = (uint8_t)(hexval(s[0]) * 16 + hexval(s[1]));
    s += 2;
  }
  return n;
}

static void dr_print_hex(const uint8_t *b, size_t n) {
  size_t i;
  if (n == 0) { putchar('-'); return; }
  for (i = 0; i < n; i++) printf("%02x", b[i]);
}

static void dr_print_event(uint32_t family, uint32_t kind, uint64_t identity, const uint8_t *p, uint32_t n) {
  printf("EV %u %u %llu %u ", (unsigned)family, (unsigned)kind, (unsigned long long)identity, (unsigned)n);
  if (family == NYN_PROGRAM_FAMILY_FILE && (kind == 4u || kind == 7u || kind == 8u) && n == 24u &&
      p[0] == 0 && p[1] == 0 && p[2] == 0 && p[3] == 0) {
    uint64_t address = 0, length = 0;
    int k;
    for (k = 0; k < 8; k++) {
      address |= (uint64_t)p[8 + k] << (8 * k);
      length |= (uint64_t)p[16 + k] << (8 * k);
    }
    printf("REF %llu ", (unsigned long long)length);
    dr_print_hex((const uint8_t *)(uintptr_t)address, (size_t)length);
  } else {
    dr_print_hex(p, n);
  }
  putchar('\n');
}

static void dr_print_queue(const nyn_program_queue *q, int sorted) {
  uint32_t order[1024];
  uint32_t i, j;
  for (i = 0; i < q->count && i < 1024; i++) order[i] = i;
  if (sorted) /* the order asynchronous reads finish in depends on the disk */
    for (i = 1; i < q->count && i < 1024; i++)
      for (j = i; j > 0 && q->events[order[j - 1]].identity > q->events[order[j]].identity; j--) {
        uint32_t t = order[j]; order[j] = order[j - 1]; order[j - 1] = t;
      }
  for (i = 0; i < q->count && i < 1024; i++) {
    const nyn_program_envelope *e = &q->events[order[i]];
    dr_print_event(e->family, e->kind, e->identity, q->bytes + e->payload_offset, e->payload_length);
  }
}

static int dr_buf(const char *name) {
  int i;
  for (i = 0; i < dr_nbufs; i++) if (strcmp(dr_bufs[i].name, name) == 0) return i;
  return -1;
}

static void dr_command(char *family, char *kind, char *id, char *spec) {
  nyn_program_envelope *c = &dr_cmds[dr_ncmds++];
  uint32_t start = dr_arena_len;
  char *tok = spec;
  c->family = (uint32_t)strtoul(family, NULL, 0);
  c->kind = (uint32_t)strtoul(kind, NULL, 0);
  c->identity = strtoull(id, NULL, 0);
  if (!(spec[0] == '-' && spec[1] == 0)) {
    while (tok != NULL && *tok) {
      char *comma = strchr(tok, ',');
      if (comma) *comma = 0;
      if (tok[0] == 'h' && tok[1] == ':') {
        dr_arena_len += (uint32_t)dr_unhex(tok + 2, dr_arena + dr_arena_len);
      } else if (tok[0] == 'a' && tok[1] == ':') {
        int b = dr_buf(tok + 2);
        uint64_t address = b < 0 ? 0 : (uint64_t)(uintptr_t)dr_bufs[b].data;
        int k;
        for (k = 0; k < 8; k++) dr_arena[dr_arena_len++] = (uint8_t)(address >> (8 * k));
      }
      tok = comma ? comma + 1 : NULL;
    }
  }
  c->payload_offset = start;
  c->payload_length = dr_arena_len - start;
}

__declspec(dllimport) int __stdcall MultiByteToWideChar(unsigned int cp, unsigned long flags, const char *from,
                                                       int n, wchar_t *to, int tn);

static void dr_dump(const char *hexpath) {
  uint8_t path[1024];
  wchar_t wide[1024];
  size_t n = dr_unhex(hexpath, path);
  int units;
  FILE *f;
  path[n] = 0;
  units = MultiByteToWideChar(65001u, 0, (const char *)path, (int)n, wide, 1023);
  wide[units > 0 ? units : 0] = 0;
  f = _wfopen(wide, L"rb");
  if (f == NULL) { puts("FILE MISSING"); return; }
  {
    uint8_t chunk[4096];
    size_t got;
    fputs("FILE ", stdout);
    {
      int any = 0;
      while ((got = fread(chunk, 1, sizeof chunk, f)) > 0) { dr_print_hex(chunk, got); any = 1; }
      if (!any) putchar('-');
    }
    putchar('\n');
  }
  fclose(f);
}

int main(int argc, char **argv) {
  static char line[1 << 21];
#ifdef NRT_LIBRARY
  /* the Noema build holds no file authority until it is given roots: --allow-read DIR, --allow-write DIR */
  {
    const char *sw = nrt_take_switches(&argc, argv);
    if (sw != NULL) { fprintf(stderr, "%s\n", sw); return 2; }
  }
#endif
  (void)argc;
  (void)argv;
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
      uint8_t *d = (uint8_t *)malloc(strlen(w[2]) / 2 + 8);
      size_t n = dr_unhex(w[2], d);
      strncpy(dr_bufs[dr_nbufs].name, w[1], 31);
      dr_bufs[dr_nbufs].data = d;
      dr_bufs[dr_nbufs].len = n;
      dr_nbufs++;
    } else if (strcmp(w[0], "Q") == 0 && nw >= 3) {
      dr_qcap = (uint32_t)strtoul(w[1], NULL, 0);
      dr_qbytes = (uint32_t)strtoul(w[2], NULL, 0);
    } else if (strcmp(w[0], "CMD") == 0 && nw >= 5) {
      dr_command(w[1], w[2], w[3], w[4]);
    } else if (strcmp(w[0], "RAW") == 0 && nw >= 6) {
      nyn_program_envelope *c = &dr_cmds[dr_ncmds++];
      c->family = (uint32_t)strtoul(w[1], NULL, 0);
      c->kind = (uint32_t)strtoul(w[2], NULL, 0);
      c->identity = strtoull(w[3], NULL, 0);
      c->payload_offset = (uint32_t)strtoul(w[4], NULL, 0);
      c->payload_length = (uint32_t)strtoul(w[5], NULL, 0);
    } else if (strcmp(w[0], "RUN") == 0) {
      static nyn_program_envelope events[1024];
      static uint8_t bytes[1 << 20];
      nyn_program_queue q;
      uint32_t queued;
      q.events = events; q.capacity = dr_qcap > 1024 ? 1024 : dr_qcap; q.count = 0;
      q.bytes = bytes; q.byte_capacity = dr_qbytes > (1u << 20) ? (1u << 20) : dr_qbytes; q.byte_count = 0;
      queued = nyn_effect_dispatch_commands(dr_cmds, (uint32_t)dr_ncmds, dr_arena, dr_arena_len, &q);
      printf("RET %u\n", (unsigned)queued);
      dr_print_queue(&q, 0);
      dr_ncmds = 0; dr_arena_len = 0; dr_qcap = 256; dr_qbytes = 65536;
    } else if (strcmp(w[0], "PRUN") == 0) {
      int i;
      memset(&dr_batch, 0, sizeof dr_batch);
      dr_batch.count = (uint32_t)dr_ncmds;
      dr_batch.byte_count = dr_arena_len;
      for (i = 0; i < dr_ncmds; i++) {
        dr_batch.records[i].family = dr_cmds[i].family;
        dr_batch.records[i].kind = dr_cmds[i].kind;
        dr_batch.records[i].identity = dr_cmds[i].identity;
        dr_batch.records[i].payload_offset = dr_cmds[i].payload_offset;
        dr_batch.records[i].payload_length = dr_cmds[i].payload_length;
      }
      if (dr_arena_len > sizeof dr_batch.bytes) { puts("PRUN too large"); return 4; }
      memcpy(dr_batch.bytes, dr_arena, dr_arena_len);
      nyn_program_dispatch(&dr_batch);
      puts("PRUN done");
      dr_ncmds = 0; dr_arena_len = 0;
    } else if (strcmp(w[0], "TAKE") == 0) {
      /* TAKE [<count> <bytes>]: the batch already holds that many (blank) events and bytes */
      static nyn_program_batch events;
      uint32_t first = nw >= 3 ? (uint32_t)strtoul(w[1], NULL, 0) : 0u;
      uint32_t order[NYN_PROGRAM_MAX_RECORDS], a, b;
      memset(&events, 0, sizeof events);
      events.count = first;
      events.byte_count = nw >= 3 ? strtoull(w[2], NULL, 0) : 0u;
      nyn_program_take_results(&events);
      printf("TAKE %u\n", (unsigned)(events.count - first));
      for (a = first; a < events.count; a++) order[a] = a;
      for (a = first + 1; a < events.count; a++)
        for (b = a; b > first && events.records[order[b - 1]].identity > events.records[order[b]].identity; b--) {
          uint32_t t = order[b]; order[b] = order[b - 1]; order[b - 1] = t;
        }
      for (a = first; a < events.count; a++) {
        const nyn_program_record *r = &events.records[order[a]];
        dr_print_event(r->family, r->kind, r->identity, events.bytes + r->payload_offset, r->payload_length);
      }
    } else if (strcmp(w[0], "WAIT") == 0 && nw >= 2) {
      Sleep((unsigned long)strtoul(w[1], NULL, 0));
    } else if (strcmp(w[0], "DUMP") == 0 && nw >= 2) {
      dr_dump(w[1]);
    } else if (strcmp(w[0], "REQ") == 0 && nw >= 6) {
      nyn_effect_request *r = &br_reqs[br_nreqs++];
      int k;
      memset(r, 0, sizeof *r);
      r->id = strtoull(w[1], NULL, 0);
      r->operation = (uint32_t)strtoul(w[2], NULL, 0);
      r->active = (uint8_t)strtoul(w[3], NULL, 0);
      r->payload_words = (uint8_t)strtoul(w[4], NULL, 0);
      r->reserved = (uint16_t)strtoul(w[5], NULL, 0);
      for (k = 0; k < 8 && 6 + k < nw; k++) r->payload[k] = strtoull(w[6 + k], NULL, 0);
    } else if (strcmp(w[0], "ARENA") == 0 && nw >= 2) {
      br_arena_len = strcmp(w[1], "-") == 0 ? 0 : dr_unhex(w[1], br_arena);
    } else if (strcmp(w[0], "HANDLES") == 0) {
      int k;
      br_nhandles = 0;
      for (k = 1; k < nw; k++) br_handles[br_nhandles++] = strtoull(w[k], NULL, 0);
    } else if (strcmp(w[0], "EXEC") == 0 && nw >= 2) {
      static nyn_effect_result results[64];
      const nyn_effect_request *rq = br_reqs;
      nyn_effect_result *rs = results;
      const uint8_t *ar = br_arena;
      uint64_t *hs = br_handles;
      uint64_t cap = (uint64_t)br_nreqs, count = (uint64_t)br_nreqs, got;
      uint64_t arena_len = br_arena_len, handle_len = br_nhandles;
      int k, i2;
      memset(results, 0xAA, sizeof results);
      for (k = 2; k < nw; k++) {
        if (strcmp(w[k], "nullreq") == 0) rq = NULL;
        else if (strcmp(w[k], "nullres") == 0) rs = NULL;
        else if (strcmp(w[k], "nullarena") == 0) ar = NULL;
        else if (strcmp(w[k], "nullhandles") == 0) hs = NULL;
        else if (strcmp(w[k], "noarena") == 0) { ar = NULL; arena_len = 0; }
        else if (strcmp(w[k], "nohandles") == 0) { hs = NULL; handle_len = 0; }
        else if (strncmp(w[k], "cap=", 4) == 0) cap = strtoull(w[k] + 4, NULL, 0);
      }
      got = nyn_effect_execute(rq, count, ar, arena_len, hs, handle_len, rs, cap, (int32_t)strtol(w[1], NULL, 0));
      printf("EXEC %llu", (unsigned long long)got);
      putchar(10);
      for (i2 = 0; i2 < br_nreqs; i2++) {
        printf("RES %d ", i2);
        dr_print_hex((const uint8_t *)&results[i2], 96);
        putchar(10);
      }
      printf("HANDLES");
      for (i2 = 0; i2 < (int)br_nhandles; i2++) printf(" %llx", (unsigned long long)br_handles[i2]);
      putchar(10);
      printf("CALLS %llu", (unsigned long long)nyn_effects_test_calls());
      putchar(10);
    } else if (strcmp(w[0], "TABLE") == 0) {
      /* the operation table's shape columns and the arena schemas, as the executor answers them */
      uint32_t code, count = nyn_effects_operation_count();
      uint32_t id, k;
      printf("OPS %u\n", (unsigned)count);
      for (code = 0; code < count; code++) {
        uint8_t shape[8];
        const char *name = nyn_effects_operation_name(code);
        memset(shape, 0, sizeof shape);
        nyn_effects_operation_shape(code, shape);
        printf("ROW %u %s %u %u %u %u %u %u %u schema=%d\n", (unsigned)code, name, shape[0], shape[1], shape[2], shape[3],
               shape[4], shape[5], shape[6], (int)nyn_effects_operation_result_schema(code));
        if (code >= 74u) printf("PERF %u %d\n", (unsigned)code, (int)nyn_effects_is_performable(code));
      }
      for (id = 0; id < 4; id++) {
        uint16_t into[10];
        memset(into, 0, sizeof into);
        if (nyn_effects_arena_schema(id, into) == 0) { printf("SCHEMA %u none\n", (unsigned)id); continue; }
        printf("SCHEMA %u", (unsigned)id);
        for (k = 0; k < 10; k++) printf(" %u", (unsigned)into[k]);
        putchar('\n');
      }
        } else if (strcmp(w[0], "ECHO") == 0) {
      printf("ECHO %s\n", nw >= 2 ? w[1] : "");
    }
    fflush(stdout);
  }
  return 0;
}
