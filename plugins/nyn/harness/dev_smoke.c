/*
 * dev_smoke.c: feeds recorded device commands (family 11) to the executor's family handler and compares the
 * replies with the recorded ones (WG-6397). The script is made by `scripts/devtrace.py` from a nyn host trace.
 * Usage: dev_smoke SCRIPT.bin. Prints one line per mismatch and a summary; exit 0 when every reply agrees.
 */
typedef struct { uint32_t kind; uint64_t ident; uint32_t len; uint8_t *data; } smoke_ev;

static smoke_ev want[100000], got[100000];
static uint32_t nwant, ngot;

static uint32_t rd32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static uint64_t rd64(const uint8_t *p) { return (uint64_t)rd32(p) | (uint64_t)rd32(p + 4) << 32; }

int main(int argc, char **argv) {
  FILE *f;
  uint8_t *buf, *p, *end;
  long size;
  static nyn_program_envelope events[NYN_PROGRAM_MAX_RECORDS];
  static uint8_t arena[1 << 20];
  uint32_t i, bad = 0, ncmd = 0;
  if (argc < 2) return 2;
  f = fopen(argv[1], "rb");
  if (f == NULL) return 2;
  fseek(f, 0, SEEK_END);
  size = ftell(f);
  fseek(f, 0, SEEK_SET);
  buf = (uint8_t *)malloc((size_t)size);
  if (fread(buf, 1, (size_t)size, f) != (size_t)size) return 2;
  fclose(f);
  p = buf;
  end = buf + size;
  while (p < end) {
    char t = (char)p[0];
    uint32_t kind = rd32(p + 1), len = rd32(p + 13);
    uint64_t ident = rd64(p + 5);
    uint8_t *payload = p + 17;
    p += 17 + len;
    if (t == 'R') {
      want[nwant].kind = kind; want[nwant].ident = ident; want[nwant].len = len; want[nwant].data = payload;
      nwant += 1;
    } else {
      uint32_t nb = rd32(p), k;
      uint8_t *work = (uint8_t *)malloc(len + 1);
      nyn_program_envelope cmd;
      nyn_program_queue q;
      memcpy(work, payload, len);
      p += 4;
      for (k = 0; k < nb; k += 1) {
        uint32_t at = rd32(p);
        uint64_t bl = rd64(p + 4);
        uint8_t *block = (uint8_t *)malloc((size_t)bl + 1);
        uint64_t addr = (uint64_t)(uintptr_t)block;
        memcpy(block, p + 12, (size_t)bl);
        /* the canonical placeholder 0xFFFF000000000000 | k is written back as the block's address */
        {
          uint32_t b;
          for (b = 0; b + 8 <= len; b += 1)
            if (rd64(work + b) == (0xFFFF000000000000ull | k)) {
              uint32_t j;
              for (j = 0; j < 8; j += 1) work[b + j] = (uint8_t)(addr >> (8 * j));
              break;
            }
        }
        (void)at;
        p += 12 + bl;
      }
      cmd.family = 11; cmd.kind = kind; cmd.identity = ident; cmd.payload_offset = 0; cmd.payload_length = len;
      q.events = events; q.capacity = NYN_PROGRAM_MAX_RECORDS; q.count = 0; q.bytes = arena; q.byte_capacity = 1 << 20; q.byte_count = 0;
      (void)nyn_effect_dispatch_commands(&cmd, 1, work, len, &q);
      for (i = 0; i < q.count; i += 1) {
        got[ngot].kind = events[i].kind; got[ngot].ident = events[i].identity; got[ngot].len = events[i].payload_length;
        got[ngot].data = (uint8_t *)malloc(events[i].payload_length + 1);
        memcpy(got[ngot].data, arena + events[i].payload_offset, events[i].payload_length);
        ngot += 1;
      }
      ncmd += 1;
    }
  }
  for (i = 0; i < nwant && i < ngot; i += 1) {
    uint32_t b, diff = 0, first = 0;
    if (want[i].kind != got[i].kind || want[i].len != got[i].len) diff = 1;
    else
      for (b = 0; b < want[i].len; b += 1)
        if (want[i].data[b] != got[i].data[b]) { if (!diff) first = b; diff += 1; }
    if (diff) {
      bad += 1;
      if (bad <= 20) {
        printf("reply %u: want kind %u len %u, got kind %u len %u; first differing byte %u (%u bytes differ)\n", i,
               want[i].kind, want[i].len, got[i].kind, got[i].len, first, diff);
        for (b = 0; (b < want[i].len || b < got[i].len) && b < 96; b += 8) {
          printf("  word %u want %016llx got %016llx\n", b / 8, b + 8 <= want[i].len ? (unsigned long long)rd64(want[i].data + b) : 0ull,
                 b + 8 <= got[i].len ? (unsigned long long)rd64(got[i].data + b) : 0ull);
        }
      }
    }
  }
  printf("commands %u, recorded replies %u, replies produced %u, mismatches %u, plans %llu, ops %llu\n", ncmd, nwant,
         ngot, bad, (unsigned long long)stub_plans, (unsigned long long)stub_ops);
  return (bad == 0 && nwant <= ngot) ? 0 : 1; /* replies of the last step are beyond the cut */
}
