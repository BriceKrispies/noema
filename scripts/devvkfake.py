"""Generates the header of fake Vulkan entry points for `scripts/devsmoke.sh` real-machine mode (WG-6397).

Reads the shim's prototypes (codegen/runtime/noema_fx_vk.c) and the machine header, and writes `#define noema_vkX`
renames plus a definition per entry point that does nothing and reports success. Included after the shim and before
the machine, so the machine's own readers and checks run for real and no Vulkan loader is touched."""
import re, sys
protos = {}
for path in ("codegen/runtime/noema_fx_vk.c", "plugins/nyn/runtime/noema_fx_device.h"):
    for line in open(path, encoding="utf8"):
        m = re.match(r"^int32_t (noema_vk[A-Za-z0-9]+)\((noema_vk_cache \*cache.*)\);\s*$", line)
        if m:
            protos[m.group(1)] = m.group(2)
out = []
for name in sorted(protos):
    out.append("#define %s fake_%s\n" % (name, name[6:]))
out.append("static uint64_t fake_next_handle = 1000;\n")
def body(name, params):
    if re.search(r"uint64_t \*out\)$", params) and (name.startswith("noema_vkCreate") or name == "noema_vkAllocateMemory"):
        return "*out = ++fake_next_handle;"
    if name in ("noema_vkCreateComputePipelines", "noema_vkCreateGraphicsPipelines"):
        return "{ uint32_t i; for (i = 0; i < count; i += 1) pipelines[i] = ++fake_next_handle; }"
    if name in ("noema_vkGetBufferMemoryRequirements", "noema_vkGetImageMemoryRequirements"):
        return "{ uint64_t *r = (uint64_t *)requirements; r[0] = 65536; r[1] = 256; ((uint32_t *)(r + 2))[0] = 0xFFFFFFFFu; }"
    if name == "noema_vkMapMemory":
        return "{ static uint8_t *fake_map; if (fake_map == 0) fake_map = (uint8_t *)calloc(1, 40u << 20); *data = fake_map; }"
    return ""
for name in sorted(protos):
    out.append("int32_t %s(%s) { (void)cache; %s return 0; }\n" % (name, protos[name], body(name, protos[name])))
open(sys.argv[1], "w", encoding="utf8", newline="\n").write("".join(out))
print("fake entry points: %d" % len(protos))
