/*
 * The reference side of the device-family agreement (WG-6397).  This file is appended to nyn's executor
 * translation unit (`executors/effect/nyn_effects.c` with its headers inlined, built by
 * `noema-fxdev bundle`), so it calls nyn's own static parsers.  Each input line is `<id> <hex bytes>`;
 * the answer is one line `<id>:<result>`, the format `NynPlugin.FxDev.probe` prints.  Built with the
 * pinned gcc and run only in the sandbox.
 */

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

static uint64_t ref_mix(uint64_t h, uint64_t x)
{
    const unsigned __int128 mod = 2305843009213693951ull;
    return (uint64_t)((((unsigned __int128)h) * 1000003u + x) % mod);
}

static void ref_err(const nyn_dv_error *error)
{
    printf("err:%u:%u:%u", (unsigned)error->phase, (unsigned)error->reason, (unsigned)error->index);
}

static void ref_case_resources(void)
{
    nyn_dv_session *s = (nyn_dv_session *)calloc(1, sizeof *s);
    nyn_dv_files files;
    nyn_dv_error error;
    uint64_t h = 7;
    uint32_t i;

    memset(&files, 0, sizeof files);
    memset(&error, 0, sizeof error);
    s->defined = 1;
    files.resources = ref_bytes;
    files.resources_bytes = ref_len;
    if (nyn_dv_parse_resources(s, &files, &error) != 0) {
        ref_err(&error);
        return;
    }
    for (i = 0; i < s->buffer_count; i += 1) {
        const nyn_dv_buffer *b = &s->buffers[i];

        h = ref_mix(h, b->id);
        h = ref_mix(h, b->usage);
        h = ref_mix(h, b->size);
        h = ref_mix(h, b->blob_offset);
        h = ref_mix(h, b->blob_length);
        h = ref_mix(h, b->owner);
        h = ref_mix(h, b->flags);
    }
    printf("ok:%u:%u:%u:%llu", (unsigned)s->buffer_count, (unsigned)s->texture_count, (unsigned)s->sampler_count,
           (unsigned long long)h);
}

static void ref_case_pipelines(void)
{
    nyn_dv_session *s = (nyn_dv_session *)calloc(1, sizeof *s);
    nyn_dv_files files;
    nyn_dv_error error;

    memset(&files, 0, sizeof files);
    memset(&error, 0, sizeof error);
    s->defined = 1;
    files.pipelines = ref_bytes;
    files.pipelines_bytes = ref_len;
    if (nyn_dv_parse_pipelines(s, &files, &error) != 0) {
        ref_err(&error);
        return;
    }
    printf("ok:%u:%u:%u", (unsigned)s->bgl_count, (unsigned)s->layout_count, (unsigned)s->pipeline_count);
}

static void ref_case_groups(void)
{
    nyn_dv_session *s = (nyn_dv_session *)calloc(1, sizeof *s);
    nyn_dv_files files;
    nyn_dv_error error;
    nyn_dv_pg *groups = NULL;

    memset(&files, 0, sizeof files);
    memset(&error, 0, sizeof error);
    s->defined = 1;
    files.groups = ref_bytes;
    files.groups_bytes = ref_len;
    if (nyn_dv_parse_groups(s, &files, &groups, &error) != 0) {
        ref_err(&error);
        return;
    }
    printf("ok:%u", (unsigned)s->group_count);
}

static void ref_case(unsigned id)
{
    switch (id) {
    case 1: ref_case_resources(); break;
    case 2: ref_case_pipelines(); break;
    case 3: ref_case_groups(); break;
    default: printf("?"); break;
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
