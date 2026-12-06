/*
 * The reference side of the GPU decoder agreement (WG-6309, G1).  This file is appended to nyn's
 * executor translation unit (`executors/effect/nyn_effects.c` with its headers inlined, built by
 * `noema-gpuagree bundle`), so it calls nyn's own static validators and decoders.  Each input line is
 * `<id> <hex bytes>`; the answer is one line `<id>:<result>`, in the format
 * `NynPlugin.FxGpuAgree` prints.  Built with the pinned gcc and run only in the sandbox.
 */


/* The runtime's allocator, which the decoders under test do not reach: plain heap blocks. */
void *nyn_buffer_alloc(size_t bytes, size_t align, nyn_arena_kind arena_kind)
{
    (void)align;
    (void)arena_kind;
    return calloc(1, bytes == 0 ? 1 : bytes);
}

void nyn_buffer_release(void *ptr, size_t bytes, nyn_arena_kind arena_kind)
{
    (void)bytes;
    (void)arena_kind;
    free(ptr);
}

static uint8_t *ref_bytes;
static size_t ref_len;

static int ref_hexval(int c)
{
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static uint64_t ref_word(size_t index)
{
    return nyn_gpu_word(ref_bytes + 8u * index);
}

static void ref_words(uint64_t *w, size_t count)
{
    size_t i;

    for (i = 0; i < count; i += 1) {
        w[i] = ref_word(i);
    }
}

static void ref_case_render(unsigned id)
{
    uint64_t w[NYN_GPU_PIPELINE_WORDS];

    memset(w, 0, sizeof w);
    switch (id) {
    case 1:
        ref_words(w, NYN_GPU_PIPELINE_WORDS);
        printf("%u", (unsigned)nyn_render_description_ok(w));
        break;
    case 2:
        printf("%u", (unsigned)nyn_render_range_ok(ref_word(0), ref_word(1)));
        break;
    case 3:
        printf("%u", (unsigned)nyn_render_ranges_overlap(ref_word(0), ref_word(1)));
        break;
    case 4:
        printf("%llu", (unsigned long long)nyn_render_stages_allowed(ref_bytes[0]));
        break;
    case 5:
        ref_words(w, NYN_GPU_PIPELINE_WORDS);
        printf("%u", (unsigned)nyn_render_bindings_ok(w, ref_bytes[8u * NYN_GPU_PIPELINE_WORDS]));
        break;
    case 6:
        printf("%u", (unsigned)nyn_render_descriptor_type(ref_word(0)));
        break;
    case 7:
        printf("%u", (unsigned)nyn_render_vk_stages(ref_word(0)));
        break;
    case 8:
        ref_words(w, NYN_GPU_PIPELINE_WORDS);
        printf("%llu", (unsigned long long)nyn_render_attribute_word(w, ref_bytes[8u * NYN_GPU_PIPELINE_WORDS]));
        break;
    case 9:
        printf("%llu", (unsigned long long)nyn_render_hash(ref_word(0), ref_bytes + 8, ref_len - 8));
        break;
    case 10:
        ref_words(w, NYN_GPU_PIPELINE_WORDS);
        printf("%llu", (unsigned long long)nyn_render_key_fingerprint(w));
        break;
    default:
        printf("?");
        break;
    }
}

/* ---- the render graph's parser ---- */

static void ref_list(const uint64_t *v, uint32_t n)
{
    uint32_t i;

    if (n == 0) {
        printf("-");
        return;
    }
    for (i = 0; i < n; i += 1) {
        printf(i == 0 ? "%llu" : ",%llu", (unsigned long long)v[i]);
    }
}

static void ref_hex(const uint8_t *v, uint32_t n)
{
    uint32_t i;

    for (i = 0; i < n; i += 1) {
        printf("%02x", (unsigned)v[i]);
    }
}

static void ref_view(const uint32_t *v)
{
    printf("%u,%u,%u,%u", (unsigned)v[0], (unsigned)v[1], (unsigned)v[2], (unsigned)v[3]);
}

static void ref_pass(const nyn_graph_pass *p)
{
    uint32_t k;

    if (p->kind == NYN_GRAPH_PASS_CLEAR) {
        printf("C:%llu:%llu", (unsigned long long)p->target, (unsigned long long)p->colour);
    } else if (p->kind == NYN_GRAPH_PASS_COPY) {
        printf("Y:%llu:%llu:%llu", (unsigned long long)p->target, (unsigned long long)p->copy_to,
               (unsigned long long)p->copy_offset);
    } else if (p->kind == NYN_GRAPH_PASS_DISPATCH) {
        printf("D:%llu:%llu:%llu:%llu:%u:", (unsigned long long)p->pipeline, (unsigned long long)p->groups[0],
               (unsigned long long)p->groups[1], (unsigned long long)p->groups[2], (unsigned)p->binding_count);
        ref_list(p->handles, 12);
        printf(":");
        ref_list(p->access, 12);
        printf(":%u:", (unsigned)p->push_bytes);
        ref_hex(p->push, 128);
    } else {
        printf("W:%llu:%llu:%llu:%llu:%llu:%llu:%llu:%llu:%llu:%llu:%llu:%u:%u:%llu:%llu:%u:",
               (unsigned long long)p->pipeline, (unsigned long long)p->colour,
               (unsigned long long)p->colour_target, (unsigned long long)p->resolve,
               (unsigned long long)p->depth_target, (unsigned long long)p->vertex,
               (unsigned long long)p->index, (unsigned long long)p->index_count,
               (unsigned long long)p->instance_count, (unsigned long long)p->first_index,
               (unsigned long long)p->first_instance, (unsigned)p->pulled, (unsigned)p->indirect,
               (unsigned long long)p->indirect_buffer, (unsigned long long)p->indirect_offset,
               (unsigned)p->binding_count);
        ref_list(p->handles, 12);
        printf(":");
        ref_list(p->access, 12);
        printf(":%u:%u:", (unsigned)p->load_ops, (unsigned)p->push_bytes);
        ref_hex(p->push, 128);
        printf(":");
        ref_view(p->view);
        printf(":");
        ref_view(p->scissor);
        printf(":%u:", (unsigned)p->extra_count);
        for (k = 0; k < p->extra_count; k += 1) {
            const nyn_graph_draw *d = &p->extra[k];

            printf(k == 0 ? "%llu/%llu/%llu/%llu/%llu/%llu/" : "|%llu/%llu/%llu/%llu/%llu/%llu/",
                   (unsigned long long)d->pipeline, (unsigned long long)d->index_count,
                   (unsigned long long)d->instance_count, (unsigned long long)d->first_index,
                   (unsigned long long)d->first_instance, (unsigned long long)d->indirect_offset);
            ref_view(d->view);
            printf("/");
            ref_view(d->scissor);
        }
    }
    printf(":%llu:", (unsigned long long)p->after);
    ref_list(p->reads, p->read_count);
    printf(":");
    ref_list(p->writes, p->write_count);
}

static void ref_graph(const uint8_t *payload, uint32_t length, int open, uint64_t range, uint32_t dim)
{
    static nyn_graph_parsed g;
    uint32_t i;

    memset(&g, 0, sizeof g);
    memset(nyn_gpu_table, 0, sizeof nyn_gpu_table);
    if (open != 0) {
        nyn_gpu_table[0].live = 1;
        nyn_gpu_table[0].handle = length >= 8 ? nyn_gpu_word(payload) : 0;
        nyn_gpu_table[0].storage_range = range;
        nyn_gpu_table[0].image_dimension = dim;
    }
    nyn_graph_why = NULL;
    if (nyn_graph_parse(payload, length, &g) == 0) {
        printf("no %s", nyn_graph_why != NULL ? nyn_graph_why : "?");
        return;
    }
    printf("H:%llu:%llu:%llu:%u:%u:%u:%llu:%llu ", (unsigned long long)g.device,
           (unsigned long long)g.sample_count, (unsigned long long)g.copy_out, (unsigned)g.upload_count,
           (unsigned)g.record_count, (unsigned)g.pass_count, (unsigned long long)g.present_window,
           (unsigned long long)g.present_target);
    printf("R ");
    if (g.resource_count == 0) {
        printf("-");
    }
    for (i = 0; i < g.resource_count; i += 1) {
        const nyn_graph_resource *r = &g.resources[i];

        printf(i == 0 ? "%llu:%llu:%u:%llu:%llu:%llu:%llu" : ",%llu:%llu:%u:%llu:%llu:%llu:%llu",
               (unsigned long long)r->handle, (unsigned long long)r->kind, (unsigned)r->resident,
               (unsigned long long)r->words[0], (unsigned long long)r->words[1],
               (unsigned long long)r->words[2], (unsigned long long)r->words[3]);
    }
    printf(" L ");
    ref_list(g.releases, g.release_count);
    printf(" U ");
    if (g.upload_count == 0) {
        printf("-");
    }
    for (i = 0; i < g.upload_count; i += 1) {
        const nyn_graph_upload *u = &g.uploads[i];
        int inside = u->data >= payload && u->data < payload + length;

        printf(i == 0 ? "%llu:%llu:%llu:%u:%s:%llu" : ",%llu:%llu:%llu:%u:%s:%llu",
               (unsigned long long)u->handle, (unsigned long long)u->kind, (unsigned long long)u->bytes,
               (unsigned)u->write, inside ? "in" : "ref",
               inside ? (unsigned long long)(u->data - payload) : (unsigned long long)(uintptr_t)u->data);
    }
    for (i = 0; i < g.pass_count; i += 1) {
        printf(" ");
        ref_pass(&g.passes[i]);
    }
    printf(" T %llu", (unsigned long long)g.copy_target);
}

static void ref_case_graph(unsigned id)
{
    uint64_t w[8];
    nyn_graph_resource res;
    const char *why = "";

    memset(w, 0, sizeof w);
    nyn_graph_why = NULL;
    switch (id) {
    case 20: {
        uint64_t range = ref_word(0) >> 8;
        int open = (int)(ref_bytes[0] & 1u);
        uint32_t dim = (uint32_t)(ref_bytes[9] | ((uint32_t)ref_bytes[10] << 8) | ((uint32_t)ref_bytes[11] << 16)
                                  | ((uint32_t)ref_bytes[12] << 24));
        uint64_t r = 0;
        uint32_t k;

        for (k = 0; k < 8; k += 1) {
            r |= (uint64_t)ref_bytes[1 + k] << (8 * k);
        }
        (void)range;
        ref_graph(ref_bytes + 13, (uint32_t)(ref_len - 13), open, r, dim);
        break;
    }
    case 21:
        if (nyn_graph_blob_ok(ref_bytes, ref_len) == 0) {
            why = nyn_graph_why != NULL ? nyn_graph_why : "?";
        }
        printf("%s", why);
        break;
    case 22: {
        uint32_t usage = 0;
        uint32_t levels = 0;
        uint32_t layers = 0;
        uint32_t samples = 0;

        if (nyn_gres_image_shape(ref_word(0), ref_word(1), ref_word(2), &usage, &levels, &layers, &samples) == 0) {
            printf("-");
        } else {
            printf("%u:%u:%u:%u", (unsigned)usage, (unsigned)levels, (unsigned)layers, (unsigned)samples);
        }
        break;
    }
    case 23:
        printf("%llu", (unsigned long long)nyn_gres_texel_total((uint32_t)ref_word(0), ref_word(1), ref_word(2),
                                                                 (uint32_t)ref_word(3), (uint32_t)ref_word(4)));
        break;
    case 24:
        memset(&res, 0, sizeof res);
        res.words[0] = ref_word(0);
        res.words[1] = ref_word(1);
        res.words[2] = ref_word(2);
        res.words[3] = ref_word(3);
        if (nyn_graph_image_texels_ok(&res, ref_word(4), (uint32_t)ref_word(5)) == 0) {
            why = nyn_graph_why != NULL ? nyn_graph_why : "?";
        }
        printf("%s", why);
        break;
    case 25:
        printf("%u", (unsigned)nyn_gres_format(ref_word(0)));
        break;
    case 26:
        printf("%llu", (unsigned long long)nyn_gres_texel_bytes((uint32_t)ref_word(0)));
        break;
    default:
        printf("?");
        break;
    }
}

static void ref_case_device(unsigned id)
{
    switch (id) {
    case 40:
        printf("%u", (unsigned)nyn_dv_payload_need((uint32_t)ref_word(0)));
        break;
    case 41: {
        const nyn_dv_format *row = nyn_dv_format_of((uint32_t)ref_word(0));

        if (row == NULL) {
            printf("-");
        } else {
            printf("%u:%u:%u", (unsigned)row->bytes, (unsigned)row->depth, (unsigned)row->vk);
        }
        break;
    }
    case 42:
        printf("%llu", (unsigned long long)nyn_dv_fnv(ref_word(0), ref_len > 8 ? ref_bytes + 8 : ref_bytes,
                                                      ref_len > 8 ? ref_len - 8 : 0));
        break;
    case 43: {
        uint8_t digest[32];
        unsigned at;

        nyn_dv_sha256(ref_bytes, ref_len, digest);
        for (at = 0; at < 32; at += 1) {
            printf("%02x", (unsigned)digest[at]);
        }
        break;
    }
    case 44: {
        nyn_dv_spv_scan scan;
        uint64_t count = ref_len / 4u;
        uint32_t *words = (uint32_t *)malloc(4u * (count + 1u));
        uint64_t at;
        size_t i;

        for (at = 0; at < count; at += 1) {
            words[at] = (uint32_t)ref_bytes[4u * at] | ((uint32_t)ref_bytes[4u * at + 1u] << 8)
                | ((uint32_t)ref_bytes[4u * at + 2u] << 16) | ((uint32_t)ref_bytes[4u * at + 3u] << 24);
        }
        if (nyn_dv_spv_scan_words(words, count, &scan) != 0) {
            printf("1");
        } else {
            printf("0:%llu:%u:%u:", (unsigned long long)scan.features, (unsigned)scan.unknown_capability,
                   (unsigned)scan.execution_model);
            for (i = 0; scan.entry[i] != ' '; i += 1) {
                printf("%02x", (unsigned)(uint8_t)scan.entry[i]);
            }
        }
        free(words);
        break;
    }
    default:
        printf("?");
        break;
    }
}

static void ref_case(unsigned id)
{
    if (id >= 40 && id <= 49) {
        ref_case_device(id);
    } else if (id >= 20 && id <= 39) {
        ref_case_graph(id);
    } else if (id >= 1 && id <= 19) {
        ref_case_render(id);
    } else {
        printf("?");
    }
}

int main(void)
{
    size_t cap = 1u << 20;
    char *line = (char *)malloc(cap);
    size_t used = 0;
    int c;

    while ((c = getchar()) != EOF) {
        if (c == '\n') {
            size_t at = 0;
            unsigned id = 0;
            size_t n;

            line[used] = '\0';
            while (at < used && line[at] >= '0' && line[at] <= '9') {
                id = id * 10u + (unsigned)(line[at] - '0');
                at += 1;
            }
            while (at < used && line[at] == ' ') {
                at += 1;
            }
            n = (used - at) / 2u;
            ref_bytes = (uint8_t *)malloc(n + 8u);
            memset(ref_bytes, 0, n + 8u);
            for (ref_len = 0; ref_len < n; ref_len += 1) {
                ref_bytes[ref_len] = (uint8_t)(ref_hexval(line[at + 2u * ref_len]) * 16
                                               + ref_hexval(line[at + 2u * ref_len + 1u]));
            }
            printf("%u:", id);
            ref_case(id);
            printf("\n");
            free(ref_bytes);
            used = 0;
        } else {
            if (used + 2 >= cap) {
                cap *= 2;
                line = (char *)realloc(line, cap);
            }
            line[used] = (char)c;
            used += 1;
        }
    }
    return 0;
}
