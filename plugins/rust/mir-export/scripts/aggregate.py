#!/usr/bin/env python3
"""Aggregate per-crate census JSON files (layer dependency order) into one report.
Usage: aggregate.py <rho-src-dir> <census-dir>"""
import json, os, re, sys, glob, collections

src, outdir = sys.argv[1], sys.argv[2]
deps = {}
for toml in glob.glob(os.path.join(src, "crates", "*", "Cargo.toml")) + glob.glob(os.path.join(src, "modules", "*", "Cargo.toml")):
    t = open(toml, encoding="utf-8").read()
    name = re.search(r'^name\s*=\s*"([^"]+)"', t, re.M).group(1)
    ds = set(re.findall(r'^(nyn-[a-z0-9-]+)\s*=\s*\{\s*path', t, re.M))
    deps[name] = ds
order, seen = [], set()
def visit(n):
    if n in seen or n not in deps: return
    seen.add(n)
    for d in sorted(deps[n]): visit(d)
    order.append(n)
for n in sorted(deps, key=lambda n: (0 if "/crates/" in n else 1, n)): visit(n)

tot = collections.Counter()
ext_classes = collections.defaultdict(lambda: collections.Counter())
ext_all = {}
gaps = collections.defaultdict(lambda: [0]*5)
shapes = collections.Counter(); panics = collections.Counter()
unsafe = collections.Counter(); shared = collections.Counter(); unordered = collections.Counter()
stmtk = collections.Counter(); termk = collections.Counter(); rvk = collections.Counter()
rows = []
for n in order:
    f = os.path.join(outdir, n.replace("-", "_") + ".lib.census.json")
    if not os.path.exists(f): continue
    c = json.load(open(f))
    sz = c["sizes"]["blob_bytes"]
    rows.append((n, c["bodies"], c["statements"], c["terminators"], sz))
    for k in ("bodies", "locals", "blocks", "statements", "terminators"): tot[k] += c[k]
    tot["blob_bytes"] += sz
    stmtk.update(c["statement_kinds"]); termk.update(c["terminator_kinds"]); rvk.update(c["rvalue_kinds"])
    for e in c["external"]:
        ext_classes[e["class"]]["refs"] += e["refs"]; ext_classes[e["class"]]["calls"] += e["calls"]
        key = e["id"]
        if key not in ext_all: ext_all[key] = dict(e)
        else:
            ext_all[key]["calls"] += e["calls"]; ext_all[key]["refs"] += e["refs"]
    for k, v in c["kernel_type_gaps"].items():
        for i, x in enumerate(("locals", "fields", "consts", "casts", "signatures")): gaps[k][i] += v[x]
    shapes.update(c["type_shapes_outside_kernel"]); panics.update(c["panics"])
    unsafe.update(c["unsafe_counts"]); shared.update(c["shared_state_counts"]); unordered.update(c["unordered_iteration_counts"])
    tot["dyn_virtual_calls"] += c["dyn"]["virtual_calls"]; tot["unresolved_generic_calls"] += c["dyn"]["unresolved_generic_calls"]
    tot["closure_bodies"] += c["dyn"]["closure_bodies"]

cls_items = collections.Counter(e["class"] for e in ext_all.values())
cls_calls = collections.Counter(); cls_reason = collections.Counter(); cls_kind = collections.defaultdict(collections.Counter)
for e in ext_all.values():
    cls_calls[e["class"]] += e["calls"]; cls_reason[e["class"] + "/" + e["reason"]] += 1; cls_kind[e["class"]][e["kind"]] += 1
# library-model work: distinct std items by kind, and the std surface by owning type/module
std_fns = [e for e in ext_all.values() if e["class"] == "std_model" and e["kind"] in ("fn", "assoc_fn")]
std_types = [e for e in ext_all.values() if e["class"] == "std_model" and e["kind"] in ("struct", "enum", "union")]
def top(items, key, n=25):
    return sorted(items, key=key, reverse=True)[:n]
out = []
w = out.append
w("# Aggregate census (rho crates/ and modules/, layer order, release profile, overflow checks off)\n")
w("crates exported: %d" % len(rows))
w("totals: " + json.dumps(tot, sort_keys=True))
w("bytes/statement (all MIR statements): %.2f ; bytes/(statement+terminator): %.2f" % (tot["blob_bytes"]/tot["statements"], tot["blob_bytes"]/(tot["statements"]+tot["terminators"])))
w("\n## Per crate (layer order): crate, bodies, statements, terminators, blob bytes, bytes/statement")
for r in rows: w("%-22s %6d %8d %7d %9d %6.1f" % (r[0], r[1], r[2], r[3], r[4], r[4]/max(r[2],1)))
w("\n## Distinct external items per class (each distinct DefPath counted once across all crates)")
w(json.dumps(dict(cls_items), sort_keys=True))
w("call sites per class: " + json.dumps(dict(cls_calls), sort_keys=True))
w("by reason: " + json.dumps(dict(cls_reason), sort_keys=True))
w("by kind: " + json.dumps({k: dict(v) for k, v in cls_kind.items()}, sort_keys=True))
w("std model: %d distinct fns/methods, %d distinct types" % (len(std_fns), len(std_types)))
w("\n## Top std model functions by call sites")
for e in top(std_fns, lambda e: e["calls"]): w("%6d  %s" % (e["calls"], e["path"]))
w("\n## Effect items (all)")
for e in sorted((e for e in ext_all.values() if e["class"] == "effect"), key=lambda e: -e["calls"]): w("%6d  %-8s %s" % (e["calls"], e["reason"], e["path"]))
w("\n## Foreign items (all)")
for e in sorted((e for e in ext_all.values() if e["class"] == "foreign"), key=lambda e: -e["calls"]): w("%6d  %-18s %s" % (e["calls"], e["reason"], e["path"]))
w("\n## Kernel type gaps (locals, fields, consts, casts, signatures)")
for k, v in sorted(gaps.items()): w("%-6s %s" % (k, v))
w("\n## Type shapes outside the kernel Ty (local-variable occurrences): " + json.dumps(dict(shapes), sort_keys=True))
w("\n## Panics / overflow: " + json.dumps(dict(panics), sort_keys=True))
w("\n## Unsafe: " + json.dumps(dict(unsafe), sort_keys=True))
w("\n## Shared state / interior mutability / threads: " + json.dumps(dict(shared), sort_keys=True))
w("\n## Unordered iteration: " + json.dumps(dict(unordered), sort_keys=True))
w("\n## Statement kinds: " + json.dumps(dict(stmtk), sort_keys=True))
w("## Terminator kinds: " + json.dumps(dict(termk), sort_keys=True))
w("## Rvalue kinds: " + json.dumps(dict(rvk), sort_keys=True))
print("\n".join(out))
