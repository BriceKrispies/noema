/*
 * dev_real.c: the replay with the REAL machine (WG-6397). Included after noema_fx_device.c, whose Vulkan calls
 * are the fakes of `scripts/devvkfake.py` (each does nothing and succeeds). The machine's own readers and checks
 * run on the plans the Noema logic produced, so a plan the machine cannot read shows here, without a GPU.
 *   - the plan op MAKE_DEVICE (1) only fills the session as the real op would after the device exists;
 *   - the setup ops (2 to 5, 10 to 13) run for real, which is what reads the layout, pipeline and group images;
 *   - the run ops (20 and above) are accepted unread (they reach Vulkan).
 * A failing setup op is printed with its code, its plan index and the machine's reason, and the replay counts it.
 */
static void (*dev_real_exec)(noema_vk_cache *, const uint64_t *, uint64_t, noema_dev_result *) = noema_dev_exec;
static uint64_t dev_real_failures, dev_real_count[64];

static void dev_real_run(noema_vk_cache *cache, const uint64_t *plan, uint64_t n, noema_dev_result *out) {
  uint64_t at = 1;
  memset(out, 0, sizeof *out);
  out->ok = 1;
  while (at + 4 <= n) {
    uint64_t code = plan[at], cnt = plan[at + 3];
    if (code == NOEMA_DV_OP_MAKE_DEVICE) {
      noema_dv_session *s = &noema_dv_sessions[plan[0] < NOEMA_DV_MAX_SESSIONS ? plan[0] : 0];
      memset(s, 0, sizeof *s);
      s->live = 1; s->ready = 1; s->cache = cache;
      noema_dv_cur cur;
      uint64_t length;
      cur.w = plan + at + 4; cur.n = cnt; cur.at = 0; cur.bad = 0;
      s->width = noema_dv_w32(&cur); s->height = noema_dv_w32(&cur); s->flags = noema_dv_w32(&cur);
      length = noema_dv_w(&cur);
      s->spv_dir = noema_dv_str(&cur, length);
      s->features = ~0ull; s->push_limit = 1u << 20;
      s->command = (void *)1; s->queue = (void *)1; s->device = (void *)1; s->timestamp_bits = 0;
      s->memory.memoryTypeCount = 1; s->memory.memoryTypes[0].propertyFlags = 0xFu;
      { noema_dv_error e; memset(&e, 0, sizeof e); if (noema_dv_make_machinery(s, &e, 0) != 0) fprintf(stderr, "REAL MACHINE: machinery refused, reason %u\n", (unsigned)e.reason); }
    } else {
      noema_dev_result r;
      /* a single-op plan: copy header and arguments */
      uint64_t *buf = (uint64_t *)malloc((size_t)(cnt + 5u) * sizeof *buf);
      memcpy(buf, plan, 1u * sizeof *buf);
      memcpy(buf + 1, plan + at, (size_t)(cnt + 4u) * sizeof *buf);
      dev_real_exec(cache, buf, cnt + 5u, &r);
      if (code < 64u) dev_real_count[code] += 1;
      free(buf);
      if (r.ok == 0) {
        dev_real_failures += 1;
        fprintf(stderr, "REAL MACHINE refused op %llu (plan index %llu): reason %llu index %llu phase %llu\n",
                (unsigned long long)code, (unsigned long long)plan[at + 2], (unsigned long long)r.reason,
                (unsigned long long)r.index, (unsigned long long)r.phase);
        fprintf(stderr, "  refused in %s\n", noema_dv_refused_in == NULL ? "?" : noema_dv_refused_in);
        fprintf(stderr, "  why: %s\n", noema_dv_why);
        *out = r;
        return;
      }
    }
    at += 4 + cnt;
  }
}
#define noema_dev_exec dev_real_run
static void dev_real_report(void) {
  unsigned k;
  fprintf(stderr, "real machine ops run:");
  for (k = 0; k < 64u; k += 1) if (dev_real_count[k] != 0) fprintf(stderr, " %u:%llu", k, (unsigned long long)dev_real_count[k]);
  fprintf(stderr, ", %llu refused\n", (unsigned long long)dev_real_failures);
}
static void __attribute__((constructor)) dev_real_hook(void) { atexit(dev_real_report); }
