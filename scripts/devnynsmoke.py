"""Builds out/devcalls/nyn.c: nyn's own effect executor (C:/dev/rho, read only) with the replay driver (WG-6397)."""
import os, re, sys
eff = "C:/dev/rho/executors/effect"; rt = "C:/dev/rho/runtime"
seen = set()
def inline(path):
    txt = open(path, encoding="utf8", errors="replace").read()
    d = os.path.dirname(path)
    out = []
    for line in txt.split("\n"):
        m = re.match(r'\s*#\s*include\s+"([^"]+)"', line)
        if not m: out.append(line); continue
        name = m.group(1); base = os.path.basename(name); found = None
        for c in [os.path.join(d, name), os.path.join(d, "..", "runtime", name), os.path.join(d, "..", "executor", name), eff + "/" + base, rt + "/" + base]:
            if os.path.exists(c): found = c; break
        if not found: out.append(line); continue
        key = os.path.realpath(found)
        if key in seen: continue
        seen.add(key); out.append(inline(found))
    return "\n".join(out)
alloc = """
#include <stdlib.h>
static uint64_t stub_plans, stub_ops;
void *nyn_buffer_alloc(size_t bytes, size_t align, nyn_arena_kind arena_kind) { (void)align; (void)arena_kind; return malloc(bytes > 0 ? bytes : 1u); }
void nyn_buffer_release(void *ptr, size_t bytes, nyn_arena_kind arena_kind) { (void)bytes; (void)arena_kind; free(ptr); }
"""
os.makedirs("out/devcalls", exist_ok=True)
t = inline(eff + "/nyn_effects.c") + alloc + open("plugins/nyn/harness/dev_smoke.c", encoding="utf8").read()
open("out/devcalls/nyn.c", "w", encoding="utf8", newline="\n").write(t)
print("nyn smoke source: %d bytes" % len(t))
