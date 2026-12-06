/*
 * noema_fx_submit.c: the driver of the graphics-submission codes of nyn's effect executor (WG-6398).
 *
 * Compiled in the translation unit of `noema_fx_nyn.c`, after it, with the Vulkan shim before both
 * (`codegen/runtime/noema_fx_vk.c`): the text is `noema_rt.c` (with `NRT_LIBRARY`), `noema_fx_file.c`, the C
 * text the Noema backend emitted for `NynPlugin.Fx.defsGpu` (`noema-fxgpuemit`), `noema_fx_vk.c`,
 * `noema_fx_nyn.c`, then this file.
 *
 * What is Noema and what is C.  Every decision of the codes 3 to 17, 19 to 28, 49 to 52 and 73 is the Noema
 * definition `NynPlugin.FxGpu.Sub.submit` (selector 16 of `fx.run`): which request is refused and how, what
 * is asked of Vulkan, in which order, from which bytes, and what is answered.  It is a replayable step
 * function: given the request, the handle table's words and the log of what its earlier actions answered, it
 * answers the next action (the table is in `NynPlugin/FxGpuSubOps.lean`).  This file performs the action and
 * appends the answer to the log.  It decides nothing: it
 *
 *   - marshals: copies a call's blobs, zeroes its out buffers, writes the fixups, takes the arguments as
 *     64-bit values, and hands them to the generated switch (`noema_fx_vk_call.inc`) over the shim's
 *     forwarding functions, the only place a Vulkan command is entered;
 *   - counts the validation messenger's messages by masks the Noema definition gave it (the callback must
 *     be C: the driver calls it from inside a Vulkan command);
 *   - copies bytes between two addresses the Noema definition named (code 49's staging write);
 *   - registers the codes with the executor core, and the per-batch cache (the shim's proc cache and the
 *     counters).
 *
 * The caller's handle table is read and written exactly as nyn does (`nyn_effect_handle_of`,
 * `nyn_effect_handle_put`): the Noema answer names the slots and values to put.
 */

/* ---- the per-batch cache ---- */

typedef struct {
  noema_vk_cache vk;      /* the batch's proc cache (nyn's `nyn_vk_proc_cache`) */
  uint32_t tally_sev[4];  /* the counters' masks, set by the Noema definition */
  uint32_t tally_typ[4];
  uint64_t tally_n[4];
} gx_cache;

static void gx_cache_clear(void *cache) { noema_vk_cache_clear(&((gx_cache *)cache)->vk); }

/* The debug messenger's callback: counts by the masks of the counters.  A zero mask matches everything.
 * The callback data is never read; the answer is VK_FALSE (the call being reported on is not aborted). */
static uint32_t __stdcall gx_message(uint32_t severity, uint32_t types, const void *data, void *user) {
  gx_cache *c = (gx_cache *)user;
  uint32_t k;
  (void)data;
  if (c == NULL) return 0;
  for (k = 0; k < 4; k += 1)
    if ((c->tally_sev[k] == 0 || (severity & c->tally_sev[k]) != 0) &&
        (c->tally_typ[k] == 0 || (types & c->tally_typ[k]) != 0))
      c->tally_n[k] += 1;
  return 0;
}

/* ---- the generated forwarding switch ---- */

#include "noema_fx_vk_call.inc"

/* ---- performing one action ---- */

static _Noreturn void gx_malformed(const char *what) {
  fprintf(stderr, "noema: the graphics-submission definition answered a malformed action (%s)\n", what);
  fx_die();
}

typedef struct {
  const uint8_t *p;
  size_t n, at;
} gx_reader;

static uint64_t gx_take(gx_reader *r, unsigned bytes) {
  uint64_t v = 0;
  unsigned k;
  if (r->n - r->at < bytes) gx_malformed("short");
  for (k = 0; k < bytes; k += 1) v |= (uint64_t)r->p[r->at + k] << (8 * k);
  r->at += bytes;
  return v;
}

#define GX_MAX_ARGS 16
#define GX_MAX_BLOBS 24
#define GX_MAX_OUTS 8

/* One call: the record is `status(4)`, the out buffers, then the blobs flagged to return. */
static uint8_t *gx_call(gx_reader *r, gx_cache *c, size_t *rlen) {
  uint32_t slot = (uint32_t)gx_take(r, 2);
  unsigned nargs = (unsigned)gx_take(r, 1), nblobs, nouts, nfix, k;
  uint8_t akind[GX_MAX_ARGS];
  uint64_t aval[GX_MAX_ARGS], args[GX_MAX_ARGS];
  uint8_t *blob[GX_MAX_BLOBS], bret[GX_MAX_BLOBS];
  size_t blen[GX_MAX_BLOBS], olen[GX_MAX_OUTS];
  uint8_t *out[GX_MAX_OUTS];
  uint8_t *rec;
  size_t total = 4, at;
  int32_t status;
  int known = 0;
  if (nargs > GX_MAX_ARGS) gx_malformed("arguments");
  for (k = 0; k < nargs; k += 1) {
    akind[k] = (uint8_t)gx_take(r, 1);
    aval[k] = gx_take(r, 8);
  }
  nblobs = (unsigned)gx_take(r, 1);
  if (nblobs > GX_MAX_BLOBS) gx_malformed("blobs");
  for (k = 0; k < nblobs; k += 1) {
    bret[k] = (uint8_t)gx_take(r, 1);
    blen[k] = (size_t)gx_take(r, 4);
    if (r->n - r->at < blen[k]) gx_malformed("blob bytes");
    blob[k] = (uint8_t *)calloc(blen[k] + 8u, 1u);
    if (blob[k] == NULL) fx_die();
    memcpy(blob[k], r->p + r->at, blen[k]);
    r->at += blen[k];
    if (bret[k]) total += blen[k];
  }
  nouts = (unsigned)gx_take(r, 1);
  if (nouts > GX_MAX_OUTS) gx_malformed("outs");
  for (k = 0; k < nouts; k += 1) {
    olen[k] = (size_t)gx_take(r, 4);
    out[k] = (uint8_t *)calloc(olen[k] + 8u, 1u);
    if (out[k] == NULL) fx_die();
    total += olen[k];
  }
  nfix = (unsigned)gx_take(r, 1);
  for (k = 0; k < nfix; k += 1) {
    unsigned b = (unsigned)gx_take(r, 1);
    size_t off = (size_t)gx_take(r, 4);
    unsigned kind = (unsigned)gx_take(r, 1);
    unsigned idx = (unsigned)gx_take(r, 4);
    uintptr_t value = 0;
    if (b >= nblobs || off + 8u > blen[b]) gx_malformed("fixup");
    if (kind == 1) {
      if (idx >= nblobs) gx_malformed("fixup blob");
      value = (uintptr_t)blob[idx];
    } else if (kind == 2) {
      if (idx >= nouts) gx_malformed("fixup out");
      value = (uintptr_t)out[idx];
    } else if (kind == 3) {
      value = (uintptr_t)gx_message;
    } else if (kind == 4) {
      value = (uintptr_t)c;
    } else {
      gx_malformed("fixup kind");
    }
    memcpy(blob[b] + off, &value, sizeof value);
  }
  for (k = 0; k < nargs; k += 1) {
    if (akind[k] == 0) {
      args[k] = aval[k];
    } else if (akind[k] == 1) {
      if (aval[k] >= nblobs) gx_malformed("argument blob");
      args[k] = (uint64_t)(uintptr_t)blob[aval[k]];
    } else if (akind[k] == 2) {
      if (aval[k] >= nouts) gx_malformed("argument out");
      args[k] = (uint64_t)(uintptr_t)out[aval[k]];
    } else {
      gx_malformed("argument kind");
    }
  }
  status = gx_vk_call(&c->vk, (int32_t)slot, args, nargs, &known);
  if (!known) gx_malformed("command");
  rec = (uint8_t *)malloc(total);
  if (rec == NULL) fx_die();
  rec[0] = (uint8_t)status;
  rec[1] = (uint8_t)((uint32_t)status >> 8);
  rec[2] = (uint8_t)((uint32_t)status >> 16);
  rec[3] = (uint8_t)((uint32_t)status >> 24);
  at = 4;
  for (k = 0; k < nouts; k += 1) {
    memcpy(rec + at, out[k], olen[k]);
    at += olen[k];
    free(out[k]);
  }
  for (k = 0; k < nblobs; k += 1) {
    if (bret[k]) {
      memcpy(rec + at, blob[k], blen[k]);
      at += blen[k];
    }
    free(blob[k]);
  }
  *rlen = total;
  return rec;
}

/* The record of an action that is not a call: one byte, or the four counters. */
static uint8_t *gx_record(size_t n) {
  uint8_t *rec = (uint8_t *)calloc(n, 1u);
  if (rec == NULL) fx_die();
  return rec;
}

/* Performs the action `act` (not the end) and answers its record. */
static uint8_t *gx_perform(const uint8_t *act, size_t alen, gx_cache *c, size_t *rlen) {
  gx_reader r;
  uint8_t *rec;
  unsigned k;
  r.p = act;
  r.n = alen;
  r.at = 1;
  switch (act[0]) {
  case 1:
    rec = gx_record(1);
    rec[0] = (noema_vk_module(&c->vk) != NULL) ? 1u : 0u;
    *rlen = 1;
    return rec;
  case 2: {
    unsigned n = (unsigned)gx_take(&r, 1);
    rec = gx_record(1);
    rec[0] = 1u;
    for (k = 0; k < n; k += 1)
      if (noema_vk_proc(&c->vk, (int32_t)gx_take(&r, 2)) == NULL) rec[0] = 0u;
    *rlen = 1;
    return rec;
  }
  case 3: {
    uint64_t instance = gx_take(&r, 8);
    unsigned which = (unsigned)gx_take(&r, 1);
    const char *name = (which == 0) ? noema_vk_name(NOEMA_VK_SLOT_CREATEDEBUGUTILSMESSENGEREXT)
                     : (which == 1) ? noema_vk_name(NOEMA_VK_SLOT_DESTROYDEBUGUTILSMESSENGEREXT)
                     : (which == 2) ? "vkGetPhysicalDeviceFeatures2" : "vkGetPhysicalDeviceFeatures";
    rec = gx_record(1);
    rec[0] = (noema_vk_get_instance_proc(&c->vk, (void *)(uintptr_t)instance, name) != NULL) ? 1u : 0u;
    *rlen = 1;
    return rec;
  }
  case 4:
    return gx_call(&r, c, rlen);
  case 5:
    for (k = 0; k < 4; k += 1) {
      c->tally_sev[k] = (uint32_t)gx_take(&r, 4);
      c->tally_typ[k] = (uint32_t)gx_take(&r, 4);
      c->tally_n[k] = 0;
    }
    rec = gx_record(1);
    rec[0] = 1u;
    *rlen = 1;
    return rec;
  case 6:
    rec = gx_record(32);
    for (k = 0; k < 4; k += 1) memcpy(rec + 8 * k, &c->tally_n[k], 8);
    *rlen = 32;
    return rec;
  case 7: {
    uint64_t dst = gx_take(&r, 8), src = gx_take(&r, 8), n = gx_take(&r, 8);
    memcpy((void *)(uintptr_t)dst, (const void *)(uintptr_t)src, (size_t)n);
    rec = gx_record(1);
    rec[0] = 1u;
    *rlen = 1;
    return rec;
  }
  default:
    gx_malformed("tag");
  }
}

/* The end: the result's fields and the handle puts. */
static void gx_finish(const uint8_t *act, size_t alen, const nyn_effect_batch *batch, nyn_effect_result *result) {
  gx_reader r;
  unsigned nwords, k, nputs;
  uint64_t code;
  r.p = act;
  r.n = alen;
  r.at = 1;
  result->failure = (uint8_t)gx_take(&r, 1);
  result->native_known = (uint8_t)gx_take(&r, 1);
  nwords = (unsigned)gx_take(&r, 1);
  if (nwords > NYN_EFFECT_PAYLOAD_WORDS) gx_malformed("words");
  code = gx_take(&r, 8);
  result->native_code = (int64_t)code;
  for (k = 0; k < nwords; k += 1) result->payload[k] = gx_take(&r, 8);
  result->payload_words = (uint8_t)nwords;
  nputs = (unsigned)gx_take(&r, 1);
  for (k = 0; k < nputs; k += 1) {
    uint64_t slot = gx_take(&r, 8);
    uint64_t value = gx_take(&r, 8);
    fx_handle_put(batch, slot, value);
  }
}

#define GX_MAX_STEPS 48

/* The handler of every graphics-submission code: replay the Noema step function until it ends. */
static void gx_handler(const nyn_effect_request *request, const nyn_effect_batch *batch,
                       nyn_effect_result *result, void *cache) {
  gx_cache *c = (gx_cache *)cache;
  size_t cap = 4096, len = 160;
  uint8_t *in = (uint8_t *)calloc(cap, 1u);
  unsigned step, k;
  if (in == NULL || c == NULL) fx_die();
  memcpy(in, request, 96);
  for (k = 0; k < 8; k += 1) fx_put64(in + 96 + 8 * k, fx_handle_of(batch, request->payload[k]));
  for (step = 0; step < GX_MAX_STEPS; step += 1) {
    size_t alen = 0, rlen = 0;
    uint8_t *act = fx_call_heap(16, (int)request->operation, 0, in, len, &alen);
    uint8_t *rec;
    if (alen == 0) gx_malformed("empty");
    if (act[0] == 0) {
      gx_finish(act, alen, batch, result);
      free(act);
      free(in);
      return;
    }
    rec = gx_perform(act, alen, c, &rlen);
    free(act);
    if (len + 4u + rlen > cap) {
      while (len + 4u + rlen > cap) cap *= 2u;
      in = (uint8_t *)realloc(in, cap);
      if (in == NULL) fx_die();
    }
    in[len] = (uint8_t)rlen;
    in[len + 1] = (uint8_t)(rlen >> 8);
    in[len + 2] = (uint8_t)(rlen >> 16);
    in[len + 3] = (uint8_t)(rlen >> 24);
    memcpy(in + len + 4, rec, rlen);
    len += 4u + rlen;
    free(rec);
  }
  gx_malformed("the handler did not end");
}

/* The codes this part handles: graphics-submission 1 to 17, 19 to 28, 49 to 52, 73. */
static const uint32_t gx_codes[] = {
  1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28,
  49, 50, 51, 52, 73
};

__attribute__((constructor)) static void gx_register(void) {
  size_t k;
  noema_fx_register_cache(sizeof(gx_cache), gx_cache_clear);
  for (k = 0; k < sizeof gx_codes / sizeof gx_codes[0]; k += 1) noema_fx_register_operation(gx_codes[k], gx_handler);
}
