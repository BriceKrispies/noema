/*
 * dev_smoke.c: feeds recorded device commands (family 11) to the executor's family handler and compares the
 * replies with the recorded ones (WG-6397). The script is made by `scripts/devtrace.py` from a nyn host trace.
 * Usage: dev_smoke SCRIPT.bin. Prints one line per mismatch and a summary; exit 0 when every reply agrees.
 */
#include <time.h>
int _fseeki64(FILE *f, long long off, int origin);
long long _ftelli64(FILE *f);
typedef struct { uint32_t cb, PageFaultCount; size_t PeakWorkingSetSize, WorkingSetSize, a, b, c, d, e, PagefileUsage, PeakPagefileUsage; } smoke_pmc;
__declspec(dllimport) int __stdcall K32GetProcessMemoryInfo(void *process, smoke_pmc *counters, uint32_t cb);
__declspec(dllimport) void *__stdcall GetCurrentProcess(void);
static double smoke_peak_mib(void) {
  smoke_pmc c;
  memset(&c, 0, sizeof c);
  c.cb = (uint32_t)sizeof c;
  K32GetProcessMemoryInfo(GetCurrentProcess(), &c, c.cb);
  return (double)c.PeakWorkingSetSize / 1048576.0;
}
void *__stdcall smoke_load_library(const char *name) __asm__("LoadLibraryA");
void *__stdcall smoke_get_proc(void *module, const char *name) __asm__("GetProcAddress");
static void (*smoke_mark)(const char *);
typedef struct { uint32_t kind; uint64_t ident; uint32_t len; uint8_t *data; } smoke_ev;

static smoke_ev want[100000], got[100000];
static uint32_t nwant, ngot;

static uint32_t rd32(const uint8_t *p) { return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }
static uint64_t rd64(const uint8_t *p) { return (uint64_t)rd32(p) | (uint64_t)rd32(p + 4) << 32; }


/* SMOKE_PROFILE=1: a thread samples the main thread's instruction pointer every millisecond; the report names the hottest functions. */
void *__stdcall smoke_create_thread(void *a, size_t b, void *f, void *p, uint32_t fl, uint32_t *id) __asm__("CreateThread");
void *__stdcall smoke_open_thread(uint32_t access, int inherit, uint32_t id) __asm__("OpenThread");
uint32_t __stdcall smoke_suspend(void *t) __asm__("SuspendThread");
uint32_t __stdcall smoke_resume(void *t) __asm__("ResumeThread");
int __stdcall smoke_get_context(void *t, void *ctx) __asm__("GetThreadContext");
uint32_t __stdcall smoke_tid(void) __asm__("GetCurrentThreadId");
void __stdcall smoke_sleep(uint32_t ms) __asm__("Sleep");
void *__stdcall smoke_module(const char *n) __asm__("GetModuleHandleA");
static void *smoke_main_thread;
static volatile int smoke_sampling;
static volatile uint32_t smoke_cur_kind = 0xFFFFu, smoke_want_kind = 0xFFFFu; /* --profile-kind K samples only while a command of kind K runs */
static uint64_t smoke_samples[200000];
static uint64_t smoke_stack[200000][24]; /* the first text addresses found above the stack pointer */
static uint64_t smoke_text_lo, smoke_text_hi, smoke_top;
static volatile uint32_t smoke_nsamples;
static uint32_t __stdcall smoke_sampler(void *unused)
{
  static char ctx_raw[1232 + 16];
  char *ctx = (char *)(((uintptr_t)ctx_raw + 15) & ~(uintptr_t)15);
  (void)unused;
  while (smoke_sampling) {
    smoke_sleep(1);
    if (smoke_want_kind != 0xFFFFu && smoke_cur_kind != smoke_want_kind) continue;
    if (smoke_suspend(smoke_main_thread) == 0xFFFFFFFFu) continue;
    *(uint32_t *)(ctx + 0x30) = 0x10001u; /* CONTEXT_CONTROL */
    if (smoke_get_context(smoke_main_thread, ctx) != 0 && smoke_nsamples < 200000u) {
      uint64_t *sp = (uint64_t *)(uintptr_t)*(uint64_t *)(ctx + 0x98);
      uint32_t w, found = 0;
      smoke_samples[smoke_nsamples] = *(uint64_t *)(ctx + 0xF8);
      for (w = 0; w < 512 && found < 24 && (uint64_t)(uintptr_t)(sp + w) < smoke_top; w += 1)
        if (sp[w] >= smoke_text_lo && sp[w] < smoke_text_hi) smoke_stack[smoke_nsamples][found++] = sp[w];
      smoke_nsamples++;
    }
    smoke_resume(smoke_main_thread);
  }
  return 0;
}
static int smoke_prof_on, smoke_prof_all;
static void smoke_profile_begin(void)
{
  uint32_t id;
  if (!smoke_prof_on || smoke_sampling) return;
  smoke_text_lo = (uint64_t)(uintptr_t)smoke_module(NULL) + 0x1000; smoke_text_hi = smoke_text_lo + 0x400000;
  smoke_main_thread = smoke_open_thread(0x1A, 0, smoke_tid()); /* SUSPEND_RESUME | GET_CONTEXT | QUERY_INFORMATION */
  smoke_sampling = 1;
  smoke_create_thread(NULL, 0, (void *)smoke_sampler, NULL, 0, &id);
}
/* --profile samples from the fifth command on (the opening and the three defines are the one-off start-up); --profile-all from the start */
static void smoke_profile_start(int argc, char **argv)
{
  int a;
  smoke_top = (uint64_t)(uintptr_t)(uintptr_t)&argc + 64;
  for (a = 1; a < argc; a += 1) {
    if (strcmp(argv[a], "--profile") == 0) smoke_prof_on = 1;
    if (strncmp(argv[a], "--profile-kind=", 15) == 0) { smoke_prof_on = 1; smoke_prof_all = 1; smoke_want_kind = (uint32_t)atoi(argv[a] + 15); }
    if (strcmp(argv[a], "--profile-all") == 0) { smoke_prof_on = 1; smoke_prof_all = 1; }
  }
  if (smoke_prof_all) smoke_profile_begin();
}
static uint64_t smoke_image_base(void) { return (uint64_t)(uintptr_t)smoke_module(NULL); }
static int smoke_cmp(const void *a, const void *c) { uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)c; return x < y ? -1 : x > y; }
static void smoke_profile_report(void)
{
  void *dbg;
  int (__stdcall *init)(void *, const char *, int);
  int (__stdcall *from)(void *, uint64_t, uint64_t *, void *);
  uint32_t i, j, shown = 0;
  static char sym[512];
  if (!smoke_sampling) return;
  smoke_sampling = 0;
  smoke_sleep(20);
  dbg = smoke_load_library("dbghelp.dll");
  init = dbg == NULL ? NULL : (int (__stdcall *)(void *, const char *, int))smoke_get_proc(dbg, "SymInitialize");
  from = dbg == NULL ? NULL : (int (__stdcall *)(void *, uint64_t, uint64_t *, void *))smoke_get_proc(dbg, "SymFromAddr");
  if (init != NULL) init(GetCurrentProcess(), NULL, 1);
  printf("samples %u\n", smoke_nsamples);
  for (i = 0; i < smoke_nsamples; i += 1) {
    uint32_t w;
    printf("S %llx", (unsigned long long)(smoke_samples[i] - smoke_image_base()));
    for (w = 0; w < 24 && smoke_stack[i][w] != 0; w += 1) printf(" %llx", (unsigned long long)(smoke_stack[i][w] - smoke_image_base()));
    printf("\n");
  }
  return;
  /* count per function name (by the symbol that contains the address) */
  {
    static char names[8192][96];
    static uint32_t counts[8192];
    uint32_t nn = 0;
    for (i = 0; i < smoke_nsamples; i += 1) {
      uint64_t disp = 0;
      const char *name = "?";
      memset(sym, 0, sizeof sym);
      *(uint32_t *)(sym + 0) = 88; /* SizeOfStruct */
      *(uint32_t *)(sym + 80) = 400; /* MaxNameLen */
      static char rvaname[4096][96];
      if (from != NULL && from(GetCurrentProcess(), smoke_samples[i], &disp, sym) != 0) name = sym + 84;
      if (name[0] == '?') { sprintf(rvaname[i & 4095], "rva %llx", (unsigned long long)(smoke_samples[i] - smoke_image_base())); name = rvaname[i & 4095]; }
      for (j = 0; j < nn; j += 1) if (strncmp(names[j], name, 95) == 0) break;
      if (j == nn && nn < 8192) { strncpy(names[nn], name, 95); counts[nn] = 0; nn += 1; }
      if (j < nn) counts[j] += 1;
    }
    for (shown = 0; shown < 3000; shown += 1) {
      uint32_t best = 0, at = 0xFFFFFFFFu;
      for (j = 0; j < nn; j += 1) if (counts[j] > best) { best = counts[j]; at = j; }
      if (at == 0xFFFFFFFFu) break;
      printf("%6u  %s\n", best, names[at]);
      counts[at] = 0;
    }
  }
}

static double kind_total[64]; static unsigned kind_count[64]; static double kind_bytes[64];
#ifdef NRT_ALLOC_STATS
static unsigned long long kind_alloc_n[64][16], kind_alloc_b[64][16];
#endif
int __stdcall smoke_process_times(void *process, unsigned long long *creation, unsigned long long *exit_time, unsigned long long *kernel, unsigned long long *user) __asm__("GetProcessTimes");
static void process_report(void)
{
  unsigned long long cr, ex, kt, ut;
  smoke_pmc c;
  memset(&c, 0, sizeof c);
  c.cb = (uint32_t)sizeof c;
  K32GetProcessMemoryInfo(GetCurrentProcess(), &c, c.cb);
  if (smoke_process_times(GetCurrentProcess(), &cr, &ex, &kt, &ut))
    printf("process: user %.2f s, kernel %.2f s, peak working set %.0f MiB, page faults %u\n", (double)ut / 1e7, (double)kt / 1e7,
           (double)c.PeakWorkingSetSize / 1048576.0, c.PageFaultCount);
}
static void kind_report(void)
{
  unsigned k;
  process_report();
  for (k = 0; k < 64; k += 1)
    if (kind_count[k] != 0) printf("kind %u: %u commands, %.2f s, %.0f payload bytes\n", k, kind_count[k], kind_total[k], kind_bytes[k]);
#ifdef NRT_ALLOC_STATS
  for (k = 0; k < 64; k += 1)
    if (kind_count[k] != 0) {
      int ai;
      printf("alloc kind %u:", k);
      for (ai = 0; ai < 16; ai += 1) if (kind_alloc_n[k][ai] != 0) printf(" [%d] %llu/%lluB", ai, kind_alloc_n[k][ai], kind_alloc_b[k][ai]);
      printf("\n");
    }
#endif
}

int main(int argc, char **argv) {
  clock_t replay_t0;
  FILE *f;
  uint8_t *buf, *p, *end;
  long long size;
  static nyn_program_envelope events[NYN_PROGRAM_MAX_RECORDS];
  static uint8_t arena[1 << 20];
  uint32_t i, bad = 0, ncmd = 0;
#ifdef NOEMA_TEL
  /* WG-6472: `--telemetry FILE [--telemetry-hz N]` anywhere in the arguments turns the telemetry on (the file's directory is
   * granted for writing, as `--allow-write` does for the valley); the switches are taken out of the argument list */
  {
    int a = 1, o = 1;
    while (a < argc) {
      if ((strcmp(argv[a], "--telemetry") == 0 || strcmp(argv[a], "--telemetry-hz") == 0) && a + 1 < argc) {
        if (argv[a][11] == 0) {
          char dir[1024];
          size_t n = strlen(argv[a + 1]);
          if (n < sizeof dir) {
            memcpy(dir, argv[a + 1], n + 1);
            while (n > 0 && dir[n - 1] != '/' && dir[n - 1] != '\\') n -= 1;
            if (n > 0) dir[n - 1] = 0;
            if (!nrt_allow_write(dir)) fprintf(stderr, "dev_smoke: cannot grant %s\n", dir);
          }
          ntel_set_path(argv[a + 1]);
        } else ntel_set_hz((uint32_t)strtoul(argv[a + 1], NULL, 10));
        a += 2;
      } else argv[o++] = argv[a++];
    }
    argc = o;
    if (ntel_path[0] != 0) { fx_init(); NTEL_BOOT(); } /* the prologue installs the grants first */
  }
#endif
  smoke_profile_start(argc, argv);
  if (argc < 2) return 2;
  if (argc >= 4) { /* argv[2]: a recording vulkan-1.dll (plugins/nyn/harness/fakevk.c), argv[3]: its call log */
    void *dll = smoke_load_library(argv[2]);
    void (*set_log)(const char *) = dll == NULL ? NULL : (void (*)(const char *))smoke_get_proc(dll, "fakevk_set_log");
    if (set_log == NULL) { fprintf(stderr, "no recording vulkan library at %s\n", argv[2]); return 2; }
    set_log(argv[3]);
    smoke_mark = (void (*)(const char *))smoke_get_proc(dll, "fakevk_mark");
  }
  f = fopen(argv[1], "rb");
  if (f == NULL) return 2;
  _fseeki64(f, 0, SEEK_END);
  size = _ftelli64(f);
  _fseeki64(f, 0, SEEK_SET);
  buf = (uint8_t *)malloc((size_t)size);
  if (fread(buf, 1, (size_t)size, f) != (size_t)size) return 2;
  fclose(f);
  p = buf;
  end = buf + size;
  replay_t0 = clock();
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
        uint8_t *block = p + 12; /* the block stays in the script's buffer: no second copy */
        uint64_t addr = (uint64_t)(uintptr_t)block;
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
      if (smoke_mark != NULL) { char mark[64]; sprintf(mark, "cmd %u kind %u", ncmd, kind); smoke_mark(mark); }
      cmd.family = 11; cmd.kind = kind; cmd.identity = ident; cmd.payload_offset = 0; cmd.payload_length = len;
      q.events = events; q.capacity = NYN_PROGRAM_MAX_RECORDS; q.count = 0; q.bytes = arena; q.byte_capacity = 1 << 20; q.byte_count = 0;
      {
        clock_t t0 = clock();
        double dt;
        smoke_cur_kind = kind;
#ifdef NRT_ALLOC_STATS
        unsigned long long as_before[16], as_bbefore[16];
        memcpy(as_before, as_n, sizeof as_before); memcpy(as_bbefore, as_b, sizeof as_bbefore);
#endif
        (void)nyn_effect_dispatch_commands(&cmd, 1, work, len, &q);
        smoke_cur_kind = 0xFFFFu;
#ifdef NRT_ALLOC_STATS
        { int ai; for (ai = 0; ai < 16; ai += 1) { kind_alloc_n[kind & 63][ai] += as_n[ai] - as_before[ai]; kind_alloc_b[kind & 63][ai] += as_b[ai] - as_bbefore[ai]; } }
#endif
        dt = (double)(clock() - t0) / CLOCKS_PER_SEC;
        kind_total[kind & 63] += dt; kind_count[kind & 63] += 1; kind_bytes[kind & 63] += len;
        if (dt > 0.2 || kind == 36 || kind == 37)
          printf("command %u kind %u payload %u block bytes %u: %.2f s, peak %.0f MiB%s", ncmd, kind, len, nb, dt, smoke_peak_mib(), "\n");
      }
      for (i = 0; i < q.count; i += 1) {
        got[ngot].kind = events[i].kind; got[ngot].ident = events[i].identity; got[ngot].len = events[i].payload_length;
        got[ngot].data = (uint8_t *)malloc(events[i].payload_length + 1);
        memcpy(got[ngot].data, arena + events[i].payload_offset, events[i].payload_length);
        ngot += 1;
      }
      ncmd += 1;
      if (ncmd == 4) smoke_profile_begin();
      if (ncmd % 2000 == 0) {
        static clock_t mark;
        clock_t now = clock();
        printf("commands %u: %.2f s since the last mark, peak %.0f MiB\n", ncmd, (double)(now - mark) / CLOCKS_PER_SEC, smoke_peak_mib());
        mark = now;
      }
    }
  }
  printf("replay: %.3f s wall over %u commands\n", (double)(clock() - replay_t0) / CLOCKS_PER_SEC, ncmd);
#ifdef NOEMA_TEL
  if (ntel_on) printf("telemetry: one span edge costs %.1f ns, %llu records, %llu dropped, %llu samples, the sampler held the program thread suspended for at most %.3f ms\n", ntel_edge_cost_ns(), (unsigned long long)ntel_stat_events(), (unsigned long long)ntel_stat_dropped(), (unsigned long long)ntel_stat_samples(), ntel_stat_stall_ms());
#endif
  smoke_profile_report();
  kind_report();
  for (i = 0; i < nwant && i < ngot; i += 1) {
    uint32_t b, diff = 0, first = 0;
    if (want[i].kind != got[i].kind || want[i].len != got[i].len) diff = 1;
    else
      for (b = 0; b < want[i].len; b += 1)
        if (want[i].data[b] != got[i].data[b]) {
          /* what a stubbed machine cannot know: a run's GPU time (word 3 of a kind 12 reply) and readback data */
          if ((want[i].kind == 12 && b >= 24 && b < 32) || (want[i].kind == 14 && b >= 32)) continue;
          if (!diff) first = b;
          diff += 1;
        }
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
  /* the other entry points of the executor object: a file command, input and window commands, a step.
   * Each goes through the entry record's `fx.run` or the window adapter and the placement policy. */
  {
    static nyn_program_batch cmds, evs;
    static const uint8_t d1[4] = {1, 0, 0, 0};
    static const uint8_t d0[4] = {0, 0, 0, 0};
    static const uint8_t dt[12] = {1, 0, 0, 0, 0, 0, 0, 0, 'a', 'b', 'c', 'd'};
    static const uint8_t dopen[10] = {100, 0, 0, 0, 100, 0, 0, 0, 'a', 'b'};
    static const uint8_t dh[8] = {1, 0, 0, 0, 0, 0, 0, 0};
    struct { uint32_t family, kind; uint64_t ident; uint32_t len; const uint8_t *data; } extra[] = {
      { NYN_PROGRAM_FAMILY_FILE, 0, 901, 0, d0 },
      { NYN_PROGRAM_FAMILY_FILE, 1, 902, 4, d1 },
      { NYN_PROGRAM_FAMILY_INPUT, 0x10, 903, 4, d0 },
      { NYN_PROGRAM_FAMILY_INPUT, 0x14, 904, 4, d0 },
      { NYN_PROGRAM_FAMILY_WINDOW, 1, 905, 12, dt },
      { NYN_PROGRAM_FAMILY_WINDOW, 0, 906, 10, dopen },
      { NYN_PROGRAM_FAMILY_WINDOW, 2, 907, 8, dh },
    };
    uint32_t x, off = 0;
    for (x = 0; x < sizeof extra / sizeof extra[0]; x += 1) {
      memcpy(cmds.bytes + off, extra[x].data, extra[x].len);
      cmds.records[x].family = extra[x].family; cmds.records[x].kind = extra[x].kind;
      cmds.records[x].identity = extra[x].ident; cmds.records[x].payload_offset = off;
      cmds.records[x].payload_length = extra[x].len;
      off += extra[x].len;
    }
    cmds.count = (uint32_t)(sizeof extra / sizeof extra[0]);
    cmds.byte_count = off;
    nyn_program_dispatch(&cmds);
    nyn_program_take_results(&evs);
    printf("extra commands %u, replies and events %u\n", cmds.count, evs.count);
    for (x = 0; x < evs.count; x += 1)
      printf("  family %u kind %u identity %llu length %u\n", evs.records[x].family, evs.records[x].kind,
             (unsigned long long)evs.records[x].identity, evs.records[x].payload_length);
    if (evs.count < 5) bad += 1;
  }
  printf("commands %u, recorded replies %u, replies produced %u, mismatches %u, plans %llu, ops %llu\n", ncmd, nwant,
         ngot, bad, (unsigned long long)stub_plans, (unsigned long long)stub_ops);
  return (bad == 0 && nwant <= ngot) ? 0 : 1; /* replies of the last step are beyond the cut */
}
