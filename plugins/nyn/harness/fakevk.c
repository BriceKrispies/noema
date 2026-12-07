/*
 * fakevk.c: a stand-in `vulkan-1.dll` that records every call and answers like a one-GPU device (WG-6397).
 * `scripts/devfakevk.py` adds one exported stub per Vulkan command name; each stub passes its eight register and
 * stack words to `fakevk_call`. Both executors (nyn's own `nyn_effects.c` and the Noema machine) are run over
 * the same recorded commands against this library; their logs are diffed by `scripts/devcalls.py`.
 *
 * Log line: `name arg0 .. arg7` then, for every argument that points at readable memory, `  [i] words...`.
 * A handle the library made prints `H<type>.<n>` (its creation ordinal inside the type), any other word that
 * points at readable memory prints `PTR`, so two runs compare modulo handles and addresses.
 */
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <stdlib.h>

typedef struct { const char *name; void *proc; } fakevk_entry;
extern const fakevk_entry fakevk_table[];
extern const unsigned fakevk_count;

static FILE *fakevk_log;
static uint64_t fakevk_next[64];
static const char *fakevk_types[64];
static unsigned fakevk_type_count;

#define HANDLE_MARK 0xFA00000000000000ull
static uint64_t fakevk_make(const char *type)
{
  unsigned t;
  for (t = 0; t < fakevk_type_count; t += 1) if (strcmp(fakevk_types[t], type) == 0) break;
  if (t == fakevk_type_count) { fakevk_types[t] = type; fakevk_type_count += 1; }
  fakevk_next[t] += 1;
  return HANDLE_MARK | ((uint64_t)t << 40) | fakevk_next[t];
}

__declspec(dllexport) void fakevk_set_log(const char *path)
{
  if (fakevk_log != NULL) fclose(fakevk_log);
  fakevk_log = fopen(path, "wb");
}
__declspec(dllexport) void fakevk_mark(const char *text)
{
  if (fakevk_log != NULL) { fprintf(fakevk_log, "== %s\n", text); fflush(fakevk_log); }
}

static int readable(uint64_t v, size_t bytes)
{
  MEMORY_BASIC_INFORMATION info;
  if (v < 0x100000000ull || v >= 0x00007FFFFFFFFFFFull) return 0;
  if (VirtualQuery((void *)(uintptr_t)v, &info, sizeof info) == 0) return 0;
  if (info.State != MEM_COMMIT || (info.Protect & (PAGE_NOACCESS | PAGE_GUARD)) != 0 || info.Protect == 0) return 0;
  if ((info.Protect & (PAGE_EXECUTE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY)) != 0) return 0;
  return (uint64_t)((uint8_t *)info.BaseAddress + info.RegionSize - (uint8_t *)(uintptr_t)v) >= bytes;
}

static void word_text(char *out, uint64_t w)
{
  if ((w & 0xFF00000000000000ull) == HANDLE_MARK) sprintf(out, "H%u.%llu", (unsigned)((w >> 40) & 0xFFFF), (unsigned long long)(w & 0xFFFFFFFFFFull));
  else if (readable(w, 1)) strcpy(out, "PTR");
  else sprintf(out, "%llx", (unsigned long long)w);
}

typedef struct { void *base; uint64_t size; uint64_t handle; } mapped;
static mapped fakevk_memory[8192];
static unsigned fakevk_memory_count;
static struct { uint64_t handle, size; } fakevk_buffers[16384];
static unsigned fakevk_buffer_count;

static uint64_t buffer_size(uint64_t h) { unsigned i; for (i = 0; i < fakevk_buffer_count; i += 1) if (fakevk_buffers[i].handle == h) return fakevk_buffers[i].size; return 0; }

static uint32_t rd32(uint64_t p) { return *(const uint32_t *)(uintptr_t)p; }
static uint64_t rd64(uint64_t p) { return *(const uint64_t *)(uintptr_t)p; }
static void wr64(uint64_t p, uint64_t v) { if (p != 0) *(uint64_t *)(uintptr_t)p = v; }
static void wr32(uint64_t p, uint32_t v) { if (p != 0) *(uint32_t *)(uintptr_t)p = v; }

static void fill_features(uint64_t chain)
{
  while (chain != 0 && readable(chain, 16)) {
    uint32_t type = rd32(chain);
    unsigned words = 0;
    if (type == 1000059000u) words = 55; else if (type == 49u) words = 12; else if (type == 51u) words = 48;
    else if (type == 53u) words = 16; else if (type == 1000286000u) words = 3;
    { unsigned i; for (i = 0; i < words; i += 1) wr32(chain + 16 + 4 * i, 1); }
    chain = rd64(chain + 8);
  }
}


/* One struct (or array of them) behind a pointer argument: its qwords, a readable pointer shown as PTR. The first
 * 16 bytes (sType and pNext) are left out. */
static void dump(const char *label, uint64_t p, uint64_t count, unsigned size)
{
  uint64_t e;
  char text[40];
  if (p == 0 || count == 0 || count > 4096 || !readable(p, (size_t)(count * size))) return;
  for (e = 0; e < count; e += 1) {
    unsigned off;
    fprintf(fakevk_log, "  %s[%llu]", label, (unsigned long long)e);
    for (off = 16; off + 8 <= size; off += 8) { word_text(text, rd64(p + e * size + off)); fprintf(fakevk_log, " %s", text); }
    if ((size - 16) % 8 != 0) fprintf(fakevk_log, " %x", rd32(p + e * size + size - 4));
    fprintf(fakevk_log, "\n");
  }
}
static void dump_raw(const char *label, uint64_t p, uint64_t count, unsigned size) /* no sType/pNext to skip */
{
  uint64_t e;
  char text[40];
  if (p == 0 || count == 0 || count > 4096 || !readable(p, (size_t)(count * size))) return;
  for (e = 0; e < count; e += 1) {
    unsigned off;
    fprintf(fakevk_log, "  %s[%llu]", label, (unsigned long long)e);
    for (off = 0; off + 8 <= size; off += 8) { word_text(text, rd64(p + e * size + off)); fprintf(fakevk_log, " %s", text); }
    if (size % 8 != 0) fprintf(fakevk_log, " %x", rd32(p + e * size + size - 4));
    fprintf(fakevk_log, "\n");
  }
}

static void decode(const char *name, const uint64_t *v)
{
#define IS2(n) (strcmp(name, n) == 0)
  if (IS2("vkCmdPipelineBarrier")) { dump("memory", v[5], v[4], 24); dump("buffer", v[7], v[6], 56); dump("image", v[9], v[8], 72); }
  else if (IS2("vkCmdBeginRendering") || IS2("vkCmdBeginRenderingKHR")) {
    uint64_t info = v[1];
    dump("rendering", info, 1, 72);
    if (info != 0 && readable(info, 72)) {
      dump("color", rd64(info + 48), rd32(info + 44), 72);
      dump("depth", rd64(info + 56), 1, 72);
    }
  }
  else if (IS2("vkCmdBindDescriptorSets")) { dump_raw("sets", v[5], v[4], 8); dump_raw("dynamic", v[7], (v[6] + 1) / 2, 8); }
  else if (IS2("vkCmdPushConstants")) dump_raw("bytes", v[5], (v[4] + 7) / 8, 8);
  else if (IS2("vkCmdCopyBuffer")) dump_raw("region", v[4], v[3], 24);
  else if (IS2("vkCmdCopyBufferToImage") || IS2("vkCmdCopyImageToBuffer")) dump_raw("region", v[5], v[4], 56);
  else if (IS2("vkCmdCopyImage")) dump_raw("region", v[6], v[5], 68);
  else if (IS2("vkCmdClearColorImage")) { dump_raw("color", v[3], 1, 16); dump_raw("range", v[5], v[4], 20); }
  else if (IS2("vkCmdSetViewport")) dump_raw("viewport", v[3], v[2], 24);
  else if (IS2("vkCmdSetScissor")) dump_raw("scissor", v[3], v[2], 16);
  else if (IS2("vkCmdSetBlendConstants")) dump_raw("constants", v[1], 1, 16);
  else if (IS2("vkQueueSubmit")) {
    dump("submit", v[2], v[1], 72);
    if (v[2] != 0 && readable(v[2], 72)) dump_raw("cmdbufs", rd64(v[2] + 48), rd32(v[2] + 40), 8);
  }
  else if (IS2("vkCreateBuffer")) dump("buffer", v[1], 1, 56);
  else if (IS2("vkCreateImage")) dump("image", v[1], 1, 88);
  else if (IS2("vkCreateImageView")) dump("view", v[1], 1, 80);
  else if (IS2("vkCreateSampler")) dump("sampler", v[1], 1, 80);
  else if (IS2("vkCreatePipelineLayout")) {
    uint64_t i2 = v[1];
    dump_raw("layout", i2, 1, 48);
    if (i2 != 0 && readable(i2, 48)) { dump_raw("sets", rd64(i2 + 24), rd32(i2 + 20), 8); dump_raw("range", rd64(i2 + 40), rd32(i2 + 32), 12); }
  }
  else if (IS2("vkCreateDescriptorSetLayout")) {
    uint64_t i2 = v[1];
    dump_raw("dslayout", i2, 1, 32);
    if (i2 != 0 && readable(i2, 32)) dump_raw("binding", rd64(i2 + 24), rd32(i2 + 20), 24);
  }
  else if (IS2("vkCreateDescriptorPool")) {
    uint64_t i2 = v[1];
    dump_raw("pool", i2, 1, 40);
    if (i2 != 0 && readable(i2, 40)) dump_raw("size", rd64(i2 + 32), rd32(i2 + 28), 8);
  }
  else if (IS2("vkAllocateDescriptorSets")) dump_raw("alloc", v[1], 1, 32);
  else if (IS2("vkAllocateMemory")) dump_raw("memory", v[1], 1, 32);
  else if (IS2("vkCreateComputePipelines") || IS2("vkCreateGraphicsPipelines")) {
    uint64_t n, k;
    for (k = 0; k < (uint32_t)v[2]; k += 1) {
      if (IS2("vkCreateComputePipelines")) {
        uint64_t i2 = v[3] + 96 * k;
        dump_raw("compute", i2, 1, 96);
        if (readable(i2, 96) && readable(rd64(i2 + 56), 1)) fprintf(fakevk_log, "  entry %s\n", (const char *)(uintptr_t)rd64(i2 + 56));
      } else {
        uint64_t i2 = v[3] + 144 * k, st, tmp;
        dump_raw("graphics", i2, 1, 144);
        if (!readable(i2, 144)) continue;
        st = rd64(i2 + 24);
        for (n = 0; n < rd32(i2 + 20); n += 1) {
          dump_raw("stage", st + 48 * n, 1, 48);
          if (readable(rd64(st + 48 * n + 24), 1)) fprintf(fakevk_log, "  entry %s\n", (const char *)(uintptr_t)rd64(st + 48 * n + 24));
        }
        dump_raw("vertexinput", rd64(i2 + 32), 1, 48);
        dump_raw("assembly", rd64(i2 + 40), 1, 32);
        dump_raw("viewport", rd64(i2 + 56), 1, 48);
        dump_raw("raster", rd64(i2 + 64), 1, 64);
        tmp = rd64(i2 + 72);
        dump_raw("multisample", tmp, 1, 48);
        if (readable(tmp, 48) && rd64(tmp + 32) != 0 && readable(rd64(tmp + 32), 4)) fprintf(fakevk_log, "  samplemask %x\n", rd32(rd64(tmp + 32)));
        dump_raw("depthstencil", rd64(i2 + 80), 1, 104);
        tmp = rd64(i2 + 88);
        dump_raw("blend", tmp, 1, 56);
        if (readable(tmp, 56)) dump_raw("attachment", rd64(tmp + 32), rd32(tmp + 28), 32);
        tmp = rd64(i2 + 96);
        dump_raw("dynamic", tmp, 1, 32);
        if (readable(tmp, 32)) dump_raw("states", rd64(tmp + 24), (rd32(tmp + 20) + 1) / 2, 8);
        tmp = rd64(i2 + 8);
        dump_raw("rendering", tmp, 1, 40);
        if (readable(tmp, 40)) dump_raw("formats", rd64(tmp + 24), (rd32(tmp + 20) + 1) / 2, 8);
      }
    }
  }
  else if (IS2("vkUpdateDescriptorSets")) {
    uint64_t k;
    dump("write", v[2], v[1], 64);
    if (v[2] != 0 && v[1] < 4096 && readable(v[2], (size_t)(64 * v[1])))
      for (k = 0; k < v[1]; k += 1) {
        uint64_t w = v[2] + 64 * k, n = rd32(w + 32);
        dump_raw("buffer_info", rd64(w + 48), n, 24);
        dump_raw("image_info", rd64(w + 40), n, 24);
      }
  }
  else if (IS2("vkCreateShaderModule")) {
    uint64_t info = v[1];
    if (info != 0 && readable(info, 32)) {
      uint64_t size = rd64(info + 24), code = rd64(info + 32), h = 1469598103934665603ull, k;
      if (readable(code, (size_t)size)) for (k = 0; k < size; k += 1) h = (h ^ ((const uint8_t *)(uintptr_t)code)[k]) * 1099511628211ull;
      fprintf(fakevk_log, "  shader bytes %llu hash %llx\n", (unsigned long long)size, (unsigned long long)h);
    }
  }
}

uint64_t fakevk_call(const char *name, const char *types, const uint64_t *raw)
{
  unsigned i;
  unsigned arity = (unsigned)strlen(types);
  uint64_t v[12];
  for (i = 0; i < 12; i += 1) v[i] = (i < arity && types[i] == 'w') ? (raw[i] & 0xFFFFFFFFull) : raw[i];
  uint64_t result = 0;
  if (strcmp(name, "vkGetInstanceProcAddr") == 0 || strcmp(name, "vkGetDeviceProcAddr") == 0) {
    const char *want = (const char *)(uintptr_t)v[1];
    unsigned k;
    if (want == NULL) return 0;
    for (k = 0; k < fakevk_count; k += 1) if (strcmp(fakevk_table[k].name, want) == 0) return (uint64_t)(uintptr_t)fakevk_table[k].proc;
    return 0;
  }
  if (fakevk_log != NULL) {
    char text[40];
    fprintf(fakevk_log, "%s", name);
    for (i = 0; i < arity; i += 1) { word_text(text, v[i]); fprintf(fakevk_log, " %s", text); }
    fprintf(fakevk_log, "\n");
    decode(name, v);
    fflush(fakevk_log);
  }
#define IS(n) (strcmp(name, n) == 0)
  if (IS("vkCreateInstance")) wr64(v[2], fakevk_make("instance"));
  else if (IS("vkCreateDevice")) wr64(v[3], fakevk_make("device"));
  else if (IS("vkEnumeratePhysicalDevices")) { if (v[2] != 0) wr64(v[2], fakevk_make("physical")); wr32(v[1], 1); }
  else if (IS("vkGetPhysicalDeviceProperties")) {
    uint8_t *p = (uint8_t *)(uintptr_t)v[1];
    memset(p, 0, 824);
    *(uint32_t *)(p + 0) = (1u << 22) | (3u << 12); *(uint32_t *)(p + 8) = 0x10DE; *(uint32_t *)(p + 12) = 1; *(uint32_t *)(p + 16) = 2;
    *(uint32_t *)(p + 296 + 32) = 256; *(uint64_t *)(p + 296 + 48) = 1; *(float *)(p + 296 + 424) = 1.0f;
  }
  else if (IS("vkGetPhysicalDeviceMemoryProperties")) {
    uint8_t *p = (uint8_t *)(uintptr_t)v[1];
    memset(p, 0, 520);
    *(uint32_t *)p = 1; *(uint32_t *)(p + 4) = 0xF; *(uint32_t *)(p + 8) = 0;
    *(uint32_t *)(p + 4 + 256) = 1; /* memoryHeapCount at 260 */
    *(uint64_t *)(p + 264) = 8ull << 30;
  }
  else if (IS("vkGetPhysicalDeviceQueueFamilyProperties")) {
    wr32(v[1], 1);
    if (v[2] != 0) { uint32_t *q = (uint32_t *)(uintptr_t)v[2]; q[0] = 7; q[1] = 1; q[2] = 64; q[3] = q[4] = q[5] = 1; }
  }
  else if (IS("vkEnumerateDeviceExtensionProperties") || IS("vkEnumerateInstanceExtensionProperties")) wr32(IS("vkEnumerateInstanceExtensionProperties") ? v[1] : v[2], 0);
  else if (IS("vkGetPhysicalDeviceFeatures2")) fill_features(v[1]);
  else if (IS("vkGetPhysicalDeviceFeatures")) { unsigned k; for (k = 0; k < 55; k += 1) wr32(v[1] + 4 * k, 1); }
  else if (IS("vkGetDeviceQueue")) wr64(v[3], fakevk_make("queue"));
  else if (IS("vkAllocateCommandBuffers")) { uint32_t n = rd32(v[1] + 28), k; for (k = 0; k < n; k += 1) wr64(v[2] + 8ull * k, fakevk_make("commandbuffer")); }
  else if (IS("vkAllocateDescriptorSets")) { uint32_t n = rd32(v[1] + 24), k; for (k = 0; k < n; k += 1) wr64(v[2] + 8ull * k, fakevk_make("descriptorset")); }
  else if (IS("vkCreateGraphicsPipelines") || IS("vkCreateComputePipelines")) { uint32_t k; for (k = 0; k < (uint32_t)v[2]; k += 1) wr64(v[5] + 8ull * k, fakevk_make("pipeline")); }
  else if (IS("vkAllocateMemory")) {
    uint64_t h = fakevk_make("memory"), size = rd64(v[1] + 16);
    if (fakevk_memory_count < 8192) { fakevk_memory[fakevk_memory_count].handle = h; fakevk_memory[fakevk_memory_count].size = size; fakevk_memory[fakevk_memory_count].base = NULL; fakevk_memory_count += 1; }
    wr64(v[3], h);
  }
  else if (IS("vkMapMemory")) {
    unsigned k;
    for (k = 0; k < fakevk_memory_count; k += 1) if (fakevk_memory[k].handle == v[1]) {
      if (fakevk_memory[k].base == NULL) fakevk_memory[k].base = calloc(1, (size_t)fakevk_memory[k].size + 4096);
      wr64(v[5], (uint64_t)(uintptr_t)fakevk_memory[k].base + v[2]);
    }
  }
  else if (IS("vkCreateBuffer")) {
    uint64_t h = fakevk_make("buffer");
    if (fakevk_buffer_count < 16384) { fakevk_buffers[fakevk_buffer_count].handle = h; fakevk_buffers[fakevk_buffer_count].size = rd64(v[1] + 24); fakevk_buffer_count += 1; }
    wr64(v[3], h);
  }
  else if (IS("vkGetBufferMemoryRequirements")) { uint64_t s = (buffer_size(v[1]) + 255) & ~255ull; wr64(v[2], s); wr64(v[2] + 8, 256); wr32(v[2] + 16, 1); }
  else if (IS("vkCreateImage")) {
    uint64_t h = fakevk_make("image");
    if (fakevk_buffer_count < 16384) {
      fakevk_buffers[fakevk_buffer_count].handle = h;
      /* extent at 28, mips at 40, layers at 44 */
      fakevk_buffers[fakevk_buffer_count].size = (uint64_t)rd32(v[1] + 28) * rd32(v[1] + 32) * rd32(v[1] + 36) * rd32(v[1] + 44) * 16ull;
      fakevk_buffer_count += 1;
    }
    wr64(v[3], h);
  }
  else if (IS("vkGetImageMemoryRequirements")) { uint64_t s = (buffer_size(v[1]) + 255) & ~255ull; wr64(v[2], s); wr64(v[2] + 8, 256); wr32(v[2] + 16, 1); }
  else if (IS("vkGetQueryPoolResults")) { if (v[5] != 0) { wr64(v[5], 1000); wr64(v[5] + 8, 2000); } }
  else if (IS("vkGetPhysicalDeviceImageFormatProperties")) { uint8_t *p = (uint8_t *)(uintptr_t)v[6]; memset(p, 0, 32); *(uint32_t *)p = 16384; *(uint32_t *)(p + 4) = 16384; *(uint32_t *)(p + 8) = 2048; *(uint32_t *)(p + 12) = 15; *(uint32_t *)(p + 16) = 2048; *(uint32_t *)(p + 20) = 1; }
  else if (strncmp(name, "vkCreate", 8) == 0 && v[3] != 0 && strstr(name, "Pipelines") == NULL) {
    wr64(v[3], fakevk_make(name + 8));
  }
  return result;
}

BOOL WINAPI DllMain(HINSTANCE h, DWORD reason, LPVOID reserved) { (void)h; (void)reason; (void)reserved; return TRUE; }
