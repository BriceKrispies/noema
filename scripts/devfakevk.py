"""Builds out/devfake/fakevk.c: plugins/nyn/harness/fakevk.c plus one exported stub per Vulkan command name found in
nyn's effect executor and in the Noema shim/machine (WG-6397). Used by `scripts/devcalls.sh`."""
import glob, re, sys, os
names = set()
roots = glob.glob("C:/dev/rho/executors/effect/*") + ["codegen/runtime/noema_fx_vk.c", "plugins/nyn/runtime/noema_fx_vk_more.c",
        "plugins/nyn/runtime/noema_fx_device.c", "plugins/nyn/runtime/noema_fx_submit.c"]
for f in roots:
    try: t = open(f, encoding="utf8", errors="replace").read()
    except OSError: continue
    for m in re.finditer(r'"(vk[A-Z][A-Za-z0-9]+)"', t): names.add(m.group(1))
    for m in re.finditer(r'\bX\((vk[A-Z][A-Za-z0-9]+),', t): names.add(m.group(1))
names = sorted(names)
arity = {}
types = {}
for path in ("codegen/runtime/noema_fx_vk.c", "plugins/nyn/runtime/noema_fx_device.h"):
    for line in open(path, encoding="utf8"):
        m = re.match(r"^int32_t noema_(vk[A-Za-z0-9]+)\(noema_vk_cache \*cache(.*)\);", line)
        if m:
            params = [x.strip() for x in m.group(2).split(",") if x.strip()]
            arity[m.group(1)] = len(params)
            types[m.group(1)] = "".join("w" if re.match(r"(const )?(uint32_t|int32_t|float)\s+\w+$", x) else "q" for x in params)
types["vkGetPhysicalDeviceFeatures2"] = "qq"
arity.update({"vkCmdBindDescriptorSets": 8, "vkCmdBlitImage": 8, "vkCmdClearDepthStencilImage": 6, "vkCmdCopyImage": 7, "vkCmdDispatch": 4, "vkCmdDispatchIndirect": 3, "vkCmdDrawIndirect": 5, "vkCmdFillBuffer": 5, "vkCmdPushConstants": 6, "vkCmdSetBlendConstants": 2, "vkCmdSetStencilReference": 3, "vkCmdUpdateBuffer": 5, "vkCreateSemaphore": 4, "vkDestroyDescriptorPool": 3, "vkDestroyDescriptorSetLayout": 3, "vkDestroyImageView": 3, "vkDestroyQueryPool": 3, "vkDestroySampler": 3, "vkDestroySemaphore": 3, "vkEnumerateDeviceExtensionProperties": 4, "vkGetPipelineExecutablePropertiesKHR": 3, "vkGetPipelineExecutableStatisticsKHR": 3, "vkGetQueryPoolResults": 8, "vkQueueWaitIdle": 1, "vkResetCommandPool": 3, "vkResetFences": 3, "vkCmdPipelineBarrier": 10, "vkCmdBeginRendering": 2, "vkQueueSubmit": 4,"vkEnumerateInstanceExtensionProperties": 3, "vkGetInstanceProcAddr": 2, "vkGetDeviceProcAddr": 2, "vkCreateInstance": 3})

body = open("plugins/nyn/harness/fakevk.c", encoding="utf8").read()
out = [body, "\n"]
for n in names:
    out.append('__declspec(dllexport) uint64_t %s(uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint64_t e, uint64_t f, uint64_t g, uint64_t h, uint64_t i, uint64_t j, uint64_t k, uint64_t l) { uint64_t v[12]; v[0]=a; v[1]=b; v[2]=c; v[3]=d; v[4]=e; v[5]=f; v[6]=g; v[7]=h; v[8]=i; v[9]=j; v[10]=k; v[11]=l; return fakevk_call("%s", "%s", v); }\n' % (n, n, types.get(n, "q" * arity.get(n, 8))))
out.append("const fakevk_entry fakevk_table[] = {\n")
for n in names: out.append('  { "%s", (void *)%s },\n' % (n, n))
out.append("  { 0, 0 } };\nconst unsigned fakevk_count = %d;\n" % len(names))
os.makedirs("out/devfake", exist_ok=True)
open("out/devfake/fakevk.c", "w", encoding="utf8", newline="\n").write("".join(out))
print("stubs: %d" % len(names))
