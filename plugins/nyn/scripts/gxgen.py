#!/usr/bin/env python3
"""Generates the Vulkan stub commands of the graphics-submission agreement (WG-6398) from the shim's
interface block (codegen/runtime/noema_fx_vk.c).  Output: C text on stdout (needs plugins/nyn/harness/gx_stub.h)."""
import re, os, sys
here = os.path.dirname(os.path.abspath(__file__))
root = os.path.join(here, '..', '..', '..')
src = open(os.path.join(root, 'codegen', 'runtime', 'noema_fx_vk.c'), encoding='utf8').read()
protos = []
seen = set()
for name, rest in re.findall(r'^int32_t noema_vk([A-Z]\w*)\(noema_vk_cache \*cache(.*?)\);$', src, re.M):
    if name in seen: continue
    seen.add(name)
    args = []
    for a in [x.strip() for x in rest.split(',') if x.strip()]:
        m = re.match(r'(.*?)(\w+)$', a)
        args.append((m.group(1).strip(), m.group(2)))
    protos.append((name, args))

HANDLES = {'device', 'instance', 'physicalDevice', 'commandBuffer', 'queue'}
# structure bytes shown for pointer arguments: (command, argument) -> C size expression
DUMPS = {
 ('CreateInstance', 'createInfo'): '64', ('CreateDevice', 'createInfo'): '72',
 ('CreateImage', 'createInfo'): '88', ('CreateBuffer', 'createInfo'): '56',
 ('CreateCommandPool', 'createInfo'): '24', ('CreateFence', 'createInfo'): '24',
 ('CreateWin32SurfaceKHR', 'createInfo'): '40', ('CreateSwapchainKHR', 'createInfo'): '104',
 ('CreateDebugUtilsMessengerEXT', 'createInfo'): '48', ('AllocateMemory', 'allocateInfo'): '32',
 ('AllocateCommandBuffers', 'allocateInfo'): '32', ('BeginCommandBuffer', 'beginInfo'): '32',
 ('CmdClearColorImage', 'color'): '16', ('CmdClearColorImage', 'ranges'): '20*rangeCount',
 ('CmdCopyBuffer', 'regions'): '24*regionCount', ('CmdCopyBufferToImage', 'regions'): '56*regionCount',
 ('CmdCopyImageToBuffer', 'regions'): '56*regionCount', ('CmdBlitImage', 'regions'): '80*regionCount',
 ('CmdPipelineBarrier', 'memory'): '24*memoryCount', ('CmdPipelineBarrier', 'buffer'): '56*bufferCount',
 ('CmdPipelineBarrier', 'image'): '72*imageCount', ('FlushMappedMemoryRanges', 'ranges'): '40*count',
 ('QueueSubmit', 'submits'): '72*submitCount', ('QueuePresentKHR', 'presentInfo'): '64',
 ('WaitForFences', 'fences'): '8*count',
}
# the pointed-to arrays of a submit and a present, shown as well
EXTRA = {
 'QueueSubmit': 'if (submitCount > 0) { const uint8_t *s = (const uint8_t *)submits; uint32_t n; uint64_t cbs; memcpy(&n, s + 40, 4); memcpy(&cbs, s + 48, 8); if (cbs != 0) gs_dump("cbs", (const void *)(uintptr_t)cbs, 8u * n); }',
 'QueuePresentKHR': 'if (presentInfo != NULL) { const uint8_t *s = (const uint8_t *)presentInfo; uint32_t n; uint64_t sw, ix; memcpy(&n, s + 32, 4); memcpy(&sw, s + 40, 8); memcpy(&ix, s + 48, 8); if (sw != 0) gs_dump("sw", (const void *)(uintptr_t)sw, 8u * n); if (ix != 0) gs_dump("ix", (const void *)(uintptr_t)ix, 4u * n); }',
}
BODY = {
 'GetPhysicalDeviceFeatures': 'memset(features, (gs.feat & 1) ? 1 : 0, 0); if (gs.feat & 1) { uint32_t k; for (k = 0; k < 55; k += 1) ((uint32_t *)features)[k] = 1; } else memset(features, 0, 220);',
 'CreateInstance': '{ const uint8_t *s = (const uint8_t *)createInfo; uint64_t pn; memcpy(&pn, s + 8, 8); if (pn != 0) { const uint8_t *m = (const uint8_t *)(uintptr_t)pn; uint64_t f, u; uint32_t t; memcpy(&t, m, 4); if (t == 1000128004u) { memcpy(&f, m + 32, 8); memcpy(&u, m + 40, 8); gs.cb = (uint32_t (*)(uint32_t, uint32_t, const void *, void *))(uintptr_t)f; gs.cb_user = (void *)(uintptr_t)u; } } *out = (void *)(uintptr_t)gs_new(); }',
 'DestroyInstance': 'gs.cb = NULL;',
 'EnumeratePhysicalDevices': 'if (devices == NULL) { *count = gs.ndev; } else { uint32_t k; for (k = 0; k < *count && k < gs.ndev; k += 1) devices[k] = (void *)(uintptr_t)(0x5001u + k); *count = (*count < gs.ndev) ? *count : gs.ndev; }',
 'GetPhysicalDeviceMemoryProperties': '{ uint32_t *w = (uint32_t *)properties; memset(properties, 0, 520); w[0] = 3; w[1] = 1; w[2] = 0; w[3] = 6; w[4] = 1; w[5] = 14; w[6] = 1; w[65] = 2; w[66] = 1048576; w[67] = 0; w[68] = 0; w[69] = 0; w[70] = 524288; w[71] = 0; w[72] = 0; w[73] = 0; }',
 'GetPhysicalDeviceQueueFamilyProperties': 'if (properties == NULL) { *count = 2; } else { uint32_t *w = (uint32_t *)properties; memset(properties, 0, 24u * (*count < 2 ? *count : 2)); if (*count >= 1) { w[0] = 7; w[1] = 4; w[2] = 64; } if (*count >= 2) { w[6] = 4; w[7] = 1; w[8] = 64; } *count = (*count < 2) ? *count : 2; }',
 'GetPhysicalDeviceSurfaceSupportKHR': '*supported = (family == 0) ? 1u : 0u;',
 'GetPhysicalDeviceSurfaceCapabilitiesKHR': '{ static const uint32_t c[13] = {2, 4, 640, 480, 1, 1, 4096, 4096, 1, 1, 1, 1, 159}; memcpy(capabilities, c, sizeof c); }',
 'GetPhysicalDeviceSurfaceFormatsKHR': 'if (formats == NULL) { *count = 2; } else { uint32_t *w = (uint32_t *)formats; if (*count >= 1) { w[0] = 44; w[1] = 0; } if (*count >= 2) { w[2] = 50; w[3] = 0; } *count = (*count < 2) ? *count : 2; }',
 'GetPhysicalDeviceSurfacePresentModesKHR': 'if (modes == NULL) { *count = 3; } else { static const uint32_t m[3] = {2, 0, 1}; uint32_t k; for (k = 0; k < *count && k < 3; k += 1) modes[k] = m[k]; *count = (*count < 3) ? *count : 3; }',
 'GetSwapchainImagesKHR': 'if (images == NULL) { *count = 3; } else { uint32_t k; for (k = 0; k < *count && k < 3; k += 1) images[k] = 0x7001u + k; *count = (*count < 3) ? *count : 3; }',
 'GetImageMemoryRequirements': '{ uint64_t w[3] = {65536, 256, 7}; memcpy(requirements, w, 24); }',
 'GetBufferMemoryRequirements': '{ uint64_t w[3] = {4096, 64, 3}; memcpy(requirements, w, 24); }',
 'MapMemory': '*data = gs.mapbuf;',
 'AcquireNextImageKHR': '*index = 1;',
 'GetDeviceQueue': '*out = (void *)(uintptr_t)(0x6001u + family * 16u + index);',
 'DestroyDebugUtilsMessengerEXT': 'gs.cb = NULL;',
 'CreateDebugUtilsMessengerEXT': '{ const uint8_t *s = (const uint8_t *)createInfo; uint64_t f, u; memcpy(&f, s + 32, 8); memcpy(&u, s + 40, 8); gs.cb = (uint32_t (*)(uint32_t, uint32_t, const void *, void *))(uintptr_t)f; gs.cb_user = (void *)(uintptr_t)u; *out = gs_new(); }',
}

def printer(ty, name, cmd):
    if '*' in ty:
        if name in HANDLES and ty.strip() == 'void *':
            return 'gs_hv((uintptr_t)%s);' % name
        return 'printf(" %%s", %s == NULL ? "0" : "P");' % name
    if ty in ('uint64_t',): return 'printf(" %%llx", (unsigned long long)%s);' % name
    return 'printf(" %%llx", (unsigned long long)(uint32_t)%s);' % name

out = []
w = out.append
w('/* generated by plugins/nyn/scripts/gxgen.py: do not edit */')
w('#define GS_COUNT %d' % len(protos))
for i, (name, args) in enumerate(protos):
    w('#define GSLOT_%s %d' % (name, i))
w('static const char *const gs_names[GS_COUNT] = {%s};' % ', '.join('"%s"' % n for n, _ in protos))
for i, (name, args) in enumerate(protos):
    if name == 'GetPhysicalDeviceFeatures2':
        w('static int32_t __stdcall gs_GetPhysicalDeviceFeatures2(void *physicalDevice, void *features)'); w('{')
        w('  uint8_t *p = (uint8_t *)features; int guard = 0;')
        w('  printf("VK GetPhysicalDeviceFeatures2"); gs_hv((uintptr_t)physicalDevice); printf(" chain=");')
        w('  while (p != NULL && guard < 8) { uint32_t t; uint64_t nx; size_t sz = 0; memcpy(&t, p, 4); memcpy(&nx, p + 8, 8); printf("%x,", (unsigned)t);')
        w('    if (t == 1000059000u) sz = 240; else if (t == 1000275000u || t == 1000276000u) sz = 24; else if (t == 51u) sz = 208;')
        w('    if (sz > 16) { size_t k; for (k = 16; k + 4 <= sz; k += 4) { uint32_t v = (t == 1000059000u) ? (uint32_t)(gs.feat & 1) : (uint32_t)((gs.feat >> 1) & 1); memcpy(p + k, &v, 4); } }')
        w('    p = (uint8_t *)(uintptr_t)nx; guard += 1; }')
        w('  putchar(10);')
        w('  { int32_t st = gs_status(GSLOT_GetPhysicalDeviceFeatures2); (void)st; }')
        w('  return 0;'); w('}')
        continue
    sig = ', '.join('%s %s' % (t if t.endswith('*') else t + ' ', n) if True else '' for t, n in args)
    w('static int32_t __stdcall gs_%s(%s)\n{' % (name, sig))
    w('  printf("VK %s");' % name)
    for t, n in args:
        w('  ' + printer(t, n, name))
    for (c, a), size in DUMPS.items():
        if c == name: w('  gs_dump("%s", %s, (size_t)(%s));' % (a, a, size))
    if name in EXTRA: w('  ' + EXTRA[name])
    w('  putchar(10);')
    w('  { int32_t st = gs_status(GSLOT_%s); if (st != 0) { gs_message(GSLOT_%s); return st; } }' % (name, name))
    body = BODY.get(name)
    if body is None:
        outs = [(t, n) for t, n in args if n in ('out', 'pipelines', 'sets') and '*' in t and not t.startswith('const')]
        for t, n in outs:
            if t.startswith('void **'): body = '*%s = (void *)(uintptr_t)gs_new();' % n
            else: body = '*%s = gs_new();' % n
    if body: w('  ' + body)
    w('  gs_message(GSLOT_%s);' % name)
    w('  return 0;\n}')
w('typedef struct { const char *name; void *fn; } gs_entry;')
w('static void *gs_GetInstanceProcAddr(void *instance, const char *name);')
w('static const gs_entry gs_table[] = {')
for name, _ in protos:
    w('  {"vk%s", (void *)gs_%s},' % (name, name))
w('  {"vkGetInstanceProcAddr", (void *)gs_GetInstanceProcAddr},')
w('  {NULL, NULL}\n};')
w('static void *gs_lookup(const char *name) { const gs_entry *e; for (e = gs_table; e->name != NULL; e += 1) if (strcmp(e->name, name) == 0) return e->fn; return NULL; }')
w('static void *gs_GetInstanceProcAddr(void *instance, const char *name) { (void)instance; return gs_lookup(name); }')
w('static int gs_slot_of(const char *name) { int k; for (k = 0; k < GS_COUNT; k += 1) if (strcmp(gs_names[k], name) == 0) return k; return -1; }')
print('\n'.join(out))
